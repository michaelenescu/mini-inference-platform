#Requires -Version 7.3
# Crée le cluster kind et y déploie tout avec Helm : TEI, passerelle, Redis et Jaeger
# Usage : .\up.ps1                         (4 workers, 1 requête sur 10 tracée)
#         .\up.ps1 -Workers 1 -TraceRatio 1
param(
    # processus uvicorn dans le pod de la passerelle
    [int]$Workers = 4,
    # part des requêtes tracées dans Jaeger, de 0 à 1
    [double]$TraceRatio = 0.1
)
$ErrorActionPreference = "Stop"
# Une commande externe (docker, kind, helm) qui échoue arrête le script
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot

$Cluster = "inference"
$TeiImage = "ghcr.io/huggingface/text-embeddings-inference:cpu-1.9"
$GatewayImage = "gateway:dev"

Write-Host "☸  1/3 Cluster kind" -ForegroundColor Cyan
$clusters = kind get clusters 2>$null
if ($clusters -contains $Cluster) {
    Write-Host " ✓ Le cluster '$Cluster' existe déjà" -ForegroundColor Green
} else {
    kind create cluster --name $Cluster --config kind-config.yaml
}

Write-Host "🖼  2/3 Images TEI et passerelle" -ForegroundColor Cyan
docker pull $TeiImage
kind load docker-image $TeiImage --name $Cluster
# Image de la passerelle construite avec le code actuel de gateway/
docker build -t $GatewayImage .
kind load docker-image $GatewayImage --name $Cluster
Write-Host " ✓ Images chargées dans le cluster" -ForegroundColor Green

Write-Host "🚀 3/3 Déploiement Helm" -ForegroundColor Cyan
# install la première fois, upgrade ensuite ; --wait attend que tous les pods soient prêts
helm upgrade --install inference chart -f chart/values-local.yaml `
    --set gateway.uvicornWorkersPerPod=$Workers --set-string tracing.sampleRatio=$TraceRatio `
    --wait --timeout 10m
# Même étiquette gateway:dev après un rebuild : on redémarre le pod pour qu'il prenne la nouvelle image
kubectl rollout restart deploy/gateway
kubectl rollout status deploy/gateway --timeout=120s

Write-Host "🎉 Prêt : passerelle http://localhost:30081, TEI http://localhost:30080, Jaeger http://localhost:16686" -ForegroundColor Green