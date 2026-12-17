#Requires -Version 7.3
# Lance les tests de charge et enregistre les CSV dans results/<mode>/
# Usage : .\bench.ps1
#         .\bench.ps1 -Duration 30s -Users 10
#         .\bench.ps1 -Replicas 2 -Modes with_cache
#         .\bench.ps1 -Modes without_cache -Replicas 4,3,2,1 -Duration 1m -SpawnRate 50
param(
    [string]$Gateway = "http://localhost:8001",
    [string]$Duration = "2m",
    [int]$Users = 50,
    [int]$SpawnRate = 10,
    [int[]]$Replicas = @(1, 2),
    [string[]]$Modes = @("without_cache", "with_cache", "randomly_cached")
)

$ErrorActionPreference = "Stop"
# Une commande externe (kubectl, docker) qui échoue arrête le script
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot
$Date = Get-Date -Format "yyyy-MM-dd"

# Un test de charge : un mode de cache, un nombre de répliques TEI
function Invoke-Bench($mode, $replicas) {
    $outDir = "results/$mode"
    New-Item -ItemType Directory -Force $outDir | Out-Null
    $prefix = "$outDir/${Date}_${replicas}replicas"

    Write-Host ""
    Write-Host "=== $mode, $replicas réplique(s) -> $prefix" -ForegroundColor Cyan

    # Nombre de pods TEI, puis attente qu'ils soient tous prêts
    kubectl scale deploy/tei --replicas=$replicas
    kubectl rollout status deploy/tei --timeout=300s

    # Cache vidé : chaque test part du même état
    docker compose exec -T redis redis-cli FLUSHALL | Out-Null

    # Locust renvoie le code 1 si des requêtes ont échoué :
    # on prévient sans arrêter les tests suivants
    $PSNativeCommandUseErrorActionPreference = $false
    .venv\Scripts\locust.exe -f "bench/locustfile_$mode.py" --host $Gateway --headless `
        -u $Users -r $SpawnRate -t $Duration --csv $prefix --only-summary
    if ($LASTEXITCODE -ne 0) { Write-Warning "Des requêtes ont échoué ($mode, $replicas répliques)" }
}

foreach ($replicas in $Replicas) {
    foreach ($mode in $Modes) {
        Invoke-Bench $mode $replicas
    }
}

Write-Host ""
Write-Host "Terminé : résultats dans results/<mode>/" -ForegroundColor Green
