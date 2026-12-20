#Requires -Version 7.3
# Démarre Redis, Jaeger, le cluster kind, TEI dans Kubernetes et la passerelle
# Deux passerelles : sur Windows (http://localhost:8001) et dans le cluster (http://localhost:30081)
# Usage : .\up.ps1                      (trace 1 requête sur 10, sans log par requête)
#         .\up.ps1 -TraceRatio 1        (trace toutes les requêtes : pour déboguer à la main)
#         .\up.ps1 -TraceRatio 0        (traçage coupé : pour comparer le bench avec et sans)
#         .\up.ps1 -AccessLog           (une ligne par requête dans la fenêtre de la passerelle)
#         .\up.ps1 -RestartGateway      (relance la passerelle si elle tourne déjà, après une modif du code)
param(
    # part des requêtes tracées dans Jaeger, de 0 à 1
    [double]$TraceRatio = 0.1,
    [switch]$AccessLog,
    [switch]$RestartGateway
)
$ErrorActionPreference = "Stop"
# Une commande externe (docker, kind, kubectl) qui échoue arrête le script
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot

$Cluster = "inference"
$TeiImage = "ghcr.io/huggingface/text-embeddings-inference:cpu-1.9"
$GatewayPort = 8001
$GatewayImage = "gateway:dev"

Write-Host "📦 1/5 Redis & Jaeger" -ForegroundColor Cyan
docker compose up -d redis jaeger
Write-Host " ✓ Redis et Jaeger démarrés (Jaeger : http://localhost:16686)" -ForegroundColor Green

Write-Host "☸  2/5 Cluster kind" -ForegroundColor Cyan
$clusters = kind get clusters 2>$null
if ($clusters -contains $Cluster) {
    Write-Host " ✓ Le cluster '$Cluster' existe déjà" -ForegroundColor Green
} else {
    kind create cluster --name $Cluster --config kind-config.yaml
}
# Jaeger branché sur le réseau Docker de kind, sous le nom "jaeger" : la passerelle du cluster lui envoie ses traces
$jaegerId = docker compose ps -q jaeger
$networks = docker inspect -f "{{json .NetworkSettings.Networks}}" $jaegerId
if ($networks -notmatch '"kind"') {
    docker network connect --alias jaeger kind $jaegerId
}
Write-Host " ✓ Jaeger joignable depuis le cluster (http://jaeger:4318)" -ForegroundColor Green

Write-Host "🖼  3/5 Images TEI et passerelle" -ForegroundColor Cyan
docker pull $TeiImage
kind load docker-image $TeiImage --name $Cluster
Write-Host " ✓ Image TEI chargée dans le cluster" -ForegroundColor Green
# Image de la passerelle construite depuis le Dockerfile, avec le code actuel de gateway/
docker build -t $GatewayImage .
kind load docker-image $GatewayImage --name $Cluster
Write-Host " ✓ Image de la passerelle construite et chargée dans le cluster" -ForegroundColor Green

Write-Host "🚀 4/5 Déploiement" -ForegroundColor Cyan
kubectl apply -f k8s/
# Même étiquette gateway:dev après un rebuild : on redémarre le pod pour qu'il prenne la nouvelle image
kubectl rollout restart deploy/gateway
kubectl rollout status deploy/tei --timeout=300s
kubectl rollout status deploy/redis --timeout=120s
kubectl rollout status deploy/gateway --timeout=120s
Write-Host " ✓ Pods TEI, Redis et passerelle prêts (passerelle du cluster : http://localhost:30081)" -ForegroundColor Green

Write-Host "🌐 5/5 Passerelle" -ForegroundColor Cyan
$running = Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue
if ($running -and $RestartGateway) {
    # Arrête l'ancienne passerelle : uvicorn ne relit pas main.py tout seul
    Stop-Process -Id $running.OwningProcess
    Start-Sleep -Seconds 1
    Write-Host " ✓ Ancienne passerelle arrêtée" -ForegroundColor Green
    $running = $null
}
if ($running) {
    Write-Host " ✓ La passerelle tourne déjà sur le port $GatewayPort (-RestartGateway pour la relancer)" -ForegroundColor Green
} else {
    # Échantillonnage des traces, lu par OpenTelemetry au démarrage
    # 0 : aucune trace envoyée (et TRACING=0 pour l'interrupteur de l'étape 6 du guide)
    $tracing = if ($TraceRatio -le 0) { "`$env:OTEL_TRACES_SAMPLER = 'always_off'; `$env:TRACING = '0'" } else { "`$env:OTEL_TRACES_SAMPLER = 'traceidratio'; `$env:OTEL_TRACES_SAMPLER_ARG = '$TraceRatio'" }
    # Sans log par requête, sauf demande : la console Windows est lente à écrire
    $logFlag = if ($AccessLog) { "" } else { "--no-access-log" }
    # Nouvelle fenêtre pwsh : réglages du traçage, venv activé, puis uvicorn
    Start-Process pwsh -WorkingDirectory $PSScriptRoot -ArgumentList `
        "-NoExit", "-Command", "$tracing; .venv\Scripts\Activate.ps1; uvicorn gateway.main:app --port $GatewayPort $logFlag"
    Write-Host " ✓ Passerelle lancée dans une nouvelle fenêtre (traces : $([math]::Round($TraceRatio * 100)) %)" -ForegroundColor Green
}

Write-Host "🎉 Prêt : passerelle Windows sur http://localhost:$GatewayPort, passerelle du cluster sur http://localhost:30081" -ForegroundColor Green
