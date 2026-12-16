#Requires -Version 7.3
# Démarre Redis, le cluster kind, TEI dans Kubernetes et la passerelle
# Usage : .\up.ps1
$ErrorActionPreference = "Stop"
# Une commande externe (docker, kind, kubectl) qui échoue arrête le script
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot

$Cluster = "inference"
$TeiImage = "ghcr.io/huggingface/text-embeddings-inference:cpu-1.9"
$GatewayPort = 8001

Write-Host "1/5 Redis" -ForegroundColor Cyan
docker compose up -d redis

Write-Host "2/5 Cluster kind" -ForegroundColor Cyan
$clusters = kind get clusters 2>$null
if ($clusters -contains $Cluster) {
    Write-Host "Le cluster '$Cluster' existe déjà"
} else {
    kind create cluster --name $Cluster --config kind-config.yaml
}

Write-Host "3/5 Image TEI" -ForegroundColor Cyan
docker pull $TeiImage
kind load docker-image $TeiImage --name $Cluster

Write-Host "4/5 Déploiement" -ForegroundColor Cyan
kubectl apply -f k8s/
kubectl rollout status deploy/tei --timeout=300s

Write-Host "5/5 Passerelle" -ForegroundColor Cyan
if (Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue) {
    Write-Host "La passerelle tourne déjà sur le port $GatewayPort"
} else {
    # Nouvelle fenêtre pwsh : venv activé, puis uvicorn
    Start-Process pwsh -WorkingDirectory $PSScriptRoot -ArgumentList `
        "-NoExit", "-Command", ".venv\Scripts\Activate.ps1; uvicorn gateway.main:app --port $GatewayPort"
}

Write-Host "Prêt : passerelle sur http://localhost:$GatewayPort" -ForegroundColor Green
