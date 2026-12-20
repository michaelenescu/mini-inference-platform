#Requires -Version 7.3
# Expérience : la passerelle dans le cluster est-elle plus rapide que celle de Windows ?
# Recrée tout (down/up, pour le nouveau port 30081), puis 4 tests sans cache d'1 minute :
#   1. passerelle Windows, 1 réplique TEI          (référence du jour)
#   2. TEI appelé directement, 1 réplique          (plafond du jour)
#   3. passerelle du cluster, 1 réplique TEI
#   4. passerelle du cluster, 2 répliques TEI
# Tout ce qui s'affiche est aussi écrit dans results/cluster-test_<date>.log
# Usage : .\cluster-test.ps1     (~10 min)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$Date = Get-Date -Format "yyyy-MM-dd_HHmm"
Start-Transcript -Path "results/cluster-test_$Date.log" | Out-Null

try {
    Write-Host "🔁 Tout recréer : le cluster doit exposer le nouveau port 30081" -ForegroundColor Cyan
    .\down.ps1
    .\up.ps1

    Write-Host "🩺 Vérifications" -ForegroundColor Cyan
    # la passerelle Windows met quelques secondes à démarrer dans sa fenêtre
    Start-Sleep -Seconds 10
    curl.exe -s http://localhost:8001/health; Write-Host "  <- passerelle Windows"
    curl.exe -s http://localhost:30081/health; Write-Host "  <- passerelle du cluster"
    # la passerelle du cluster trouve-t-elle Jaeger par son nom ?
    kubectl exec deploy/gateway -- python -c "import socket; print('jaeger =', socket.gethostbyname('jaeger'))"

    Write-Host "1️⃣  Passerelle Windows" -ForegroundColor Cyan
    .\bench.ps1 -Modes without_cache -Replicas 1

    Write-Host "2️⃣  TEI direct" -ForegroundColor Cyan
    kubectl scale deploy/tei --replicas=1
    kubectl rollout status deploy/tei --timeout=300s
    New-Item -ItemType Directory -Force results/tei_direct | Out-Null
    $PSNativeCommandUseErrorActionPreference = $false
    .venv\Scripts\locust.exe -f bench/locustfile_tei_direct.py --host http://localhost:30080 --headless `
        -u 50 -r 50 -t 1m --csv "results/tei_direct/${Date}_1replicas" --only-summary

    Write-Host "3️⃣ 4️⃣  Passerelle du cluster, 1 puis 2 répliques" -ForegroundColor Cyan
    .\bench.ps1 -Cluster -Modes without_cache -Replicas 1,2

    Write-Host "📊 CPU des pods à la fin" -ForegroundColor Cyan
    docker stats --no-stream inference-control-plane

    Write-Host "🧵 Analyse des traces" -ForegroundColor Cyan
    Get-ChildItem results/without_cache -Filter "*_traces.json" |
        Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-30) } |
        ForEach-Object {
            Write-Host "--- $($_.Name)"
            .venv\Scripts\python.exe scripts/analyze_traces.py $_.FullName
        }
    Write-Host "✓ Expérience terminée" -ForegroundColor Green
}
finally {
    Stop-Transcript | Out-Null
}
