#Requires -Version 7.3
# Lance les tests de charge et enregistre les CSV dans results/<mode>/
# Usage : .\bench.ps1
#         .\bench.ps1 -Duration 2m           (mesure plus longue, plus stable)
#         .\bench.ps1 -Duration 30s -Users 10
#         .\bench.ps1 -Replicas 2 -Modes with_cache
#         .\bench.ps1 -Modes without_cache -Replicas 4,3,2,1 -Duration 1m -SpawnRate 50
#         .\bench.ps1 -Cluster                (passerelle du cluster, port 30081, fichiers en _k8s_w1_)
#         .\bench.ps1 -Cluster -Workers 1,4 -Modes without_cache -Replicas 1,2
#                                             (1 puis 4 processus uvicorn dans le pod de la passerelle)
param(
    [string]$Gateway = "http://localhost:8001",
    # teste la passerelle qui tourne dans le cluster au lieu de celle de Windows
    [switch]$Cluster,
    # processus uvicorn de la passerelle du cluster (ignoré sans -Cluster)
    [int[]]$Workers = @(1),
    # 1 minute suffit : le débit est stable après ~15 s (voir les _stats_history.csv)
    [string]$Duration = "1m",
    [int]$Users = 50,
    # 50 utilisateurs/s : tous lancés en 1 s au lieu de 5
    [int]$SpawnRate = 50,
    [int[]]$Replicas = @(1, 2),
    [string[]]$Modes = @("without_cache", "with_cache", "randomly_cached")
)

$ErrorActionPreference = "Stop"
# Une commande externe (kubectl, docker) qui échoue arrête le script
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot
# Date and time in the file names: two runs on the same day no longer overwrite each other
$Date = Get-Date -Format "yyyy-MM-dd_HHmm"
$Start = Get-Date

# Passerelle du cluster : son port, son Redis (dans le cluster), son nom dans Jaeger, et _k8s_ dans les fichiers
if ($Cluster -and -not $PSBoundParameters.ContainsKey("Gateway")) { $Gateway = "http://localhost:30081" }
$JaegerService = if ($Cluster) { "gateway-k8s" } else { "gateway" }
$Tag = ""
# La passerelle Windows n'a qu'un réglage : un seul passage de la boucle des workers
if (-not $Cluster) { $Workers = @(1) }

# Durée estimée : chaque test dure $Duration, plus ~10 s de démarrage et d'arrêt de Locust
$seconds = if ($Duration -match '^(\d+)m$') { [int]$Matches[1] * 60 } elseif ($Duration -match '^(\d+)s$') { [int]$Matches[1] } else { 60 }
$tests = $Workers.Count * $Replicas.Count * $Modes.Count
$estimate = [math]::Ceiling($tests * ($seconds + 10) / 60)
Write-Host "⏱  $tests test(s) de $Duration : environ $estimate min, sans compter les changements de répliques" -ForegroundColor Yellow

# Un test de charge : un mode de cache, un nombre de répliques TEI
function Invoke-Bench($mode, $replicaCount) {
    $outDir = "results/$mode"
    New-Item -ItemType Directory -Force $outDir | Out-Null
    $prefix = "$outDir/${Date}_${Tag}${replicaCount}replicas"

    Write-Host ""
    Write-Host "=== $mode, $replicaCount réplique(s) -> $prefix" -ForegroundColor Cyan

    # Cache vidé : chaque test part du même état
    if ($Cluster) { kubectl exec deploy/redis -- redis-cli FLUSHALL | Out-Null }
    else { docker compose exec -T redis redis-cli FLUSHALL | Out-Null }

    # Locust renvoie le code 1 si des requêtes ont échoué :
    # on prévient sans arrêter les tests suivants
    $PSNativeCommandUseErrorActionPreference = $false
    $testStart = Get-Date
    Write-Host " ▶ Début : $($testStart.ToString('HH:mm:ss'))"
    .venv\Scripts\locust.exe -f "bench/locustfile_$mode.py" --host $Gateway --headless `
        -u $Users -r $SpawnRate -t $Duration --csv $prefix --only-summary
    $exitCode = $LASTEXITCODE
    $testEnd = Get-Date
    Write-Host " ■ Fin : $($testEnd.ToString('HH:mm:ss'))"
    if ($exitCode -ne 0) { Write-Warning "Des requêtes ont échoué ($mode, $replicaCount répliques)" }
    Write-RunLog $testStart $testEnd $mode $replicaCount $prefix $exitCode
    Save-Traces $testStart $testEnd $prefix
}

# Traces du test récupérées dans Jaeger et enregistrées à côté des CSV : <prefix>_traces.json
# Analyse : python scripts/analyze_traces.py <prefix>_traces.json
function Save-Traces($start, $end, $prefix) {
    # Pas d'arrêt si Jaeger ne répond pas : les CSV de Locust suffisent
    $PSNativeCommandUseErrorActionPreference = $false
    # Jaeger a besoin de quelques secondes pour recevoir les derniers lots de spans
    Start-Sleep -Seconds 5
    # API v3 de Jaeger : dates au format ISO en UTC
    $iso = { param($d) ([DateTimeOffset]$d).UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ssZ") }
    $url = "http://localhost:16686/api/v3/traces?query.service_name=$JaegerService" +
        "&query.start_time_min=$(& $iso $start)&query.start_time_max=$(& $iso $end.AddSeconds(5))" +
        "&query.search_depth=5000"
    $status = curl.exe -s -w "%{http_code}" -o "${prefix}_traces.json" $url
    if ($status -eq "200") { Write-Host " 🧵 Traces enregistrées : ${prefix}_traces.json" }
    else { Write-Warning "Traces non récupérées depuis Jaeger (HTTP $status) : voir ${prefix}_traces.json" }
}

# Journal des tests : une ligne par test dans results/runs.csv, avec un lien Jaeger sur sa période
function Write-RunLog($start, $end, $mode, $replicaCount, $prefix, $exitCode) {
    $logFile = "results/runs.csv"
    if (-not (Test-Path $logFile)) {
        "start,end,mode,replicas,users,spawn_rate,duration,gateway,csv_prefix,locust_exit_code,jaeger_url" |
            Out-File $logFile -Encoding utf8
    }
    # Jaeger veut des microsecondes depuis 1970 (UTC)
    $us = { param($d) ([DateTimeOffset]$d).ToUnixTimeMilliseconds() * 1000 }
    $jaeger = "http://localhost:16686/search?service=$JaegerService&lookback=custom&limit=200" +
        "&start=$(& $us $start)&end=$(& $us $end)"
    $line = @(
        $start.ToString("yyyy-MM-ddTHH:mm:ss"), $end.ToString("yyyy-MM-ddTHH:mm:ss"),
        $mode, $replicaCount, $Users, $SpawnRate, $Duration, $Gateway, $prefix, $exitCode, $jaeger
    ) -join ","
    $line | Out-File $logFile -Append -Encoding utf8
    Write-Host " 🔎 Traces de ce test : $jaeger"
}

foreach ($workerCount in $Workers) {
    if ($Cluster) {
        # Nombre de processus uvicorn : Kubernetes recrée le pod avec la nouvelle valeur
        Write-Host ""
        Write-Host "⚙  $workerCount worker(s) uvicorn dans la passerelle du cluster" -ForegroundColor Cyan
        kubectl set env deploy/gateway WORKERS=$workerCount
        kubectl rollout status deploy/gateway --timeout=120s
        $Tag = "k8s_w${workerCount}_"
    }
    # Nom différent de $Replicas : PowerShell ne distingue pas les majuscules, $replicas écraserait la liste
    foreach ($replicaCount in $Replicas) {
        # Nombre de pods TEI, une seule fois pour tous les modes, puis attente qu'ils soient prêts
        Write-Host ""
        Write-Host "☸  $replicaCount réplique(s) TEI" -ForegroundColor Cyan
        kubectl scale deploy/tei --replicas=$replicaCount
        kubectl rollout status deploy/tei --timeout=300s

        foreach ($mode in $Modes) {
            Invoke-Bench $mode $replicaCount
        }
    }
}

Write-Host ""
$elapsed = [math]::Round(((Get-Date) - $Start).TotalMinutes, 1)
Write-Host "✓ Terminé en $elapsed min : résultats dans results/<mode>/" -ForegroundColor Green
