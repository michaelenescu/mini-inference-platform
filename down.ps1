#Requires -Version 7.3
# Arrête la passerelle, supprime le cluster kind et arrête les conteneurs Compose (Redis, Jaeger)
# Usage : .\down.ps1
# Pas d'arrêt sur erreur : on veut tout arrêter, même si une étape échoue
Set-Location $PSScriptRoot

$GatewayPort = 8001

Write-Host "🛑 1/3 Passerelle" -ForegroundColor Cyan
$conn = Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue
if ($conn) {
    Stop-Process -Id $conn.OwningProcess
    Write-Host " ✓ Passerelle arrêtée" -ForegroundColor Green
} else {
    Write-Host " – La passerelle ne tournait pas"
}

Write-Host "☸  2/3 Cluster kind" -ForegroundColor Cyan
kind delete cluster --name inference
# No stop on error here: show whether the step worked
if ($LASTEXITCODE -eq 0) { Write-Host " ✓ Cluster supprimé" -ForegroundColor Green }
else { Write-Host " ⚠ La suppression du cluster a échoué" -ForegroundColor Yellow }

Write-Host "🐳 3/3 Redis et Jaeger" -ForegroundColor Cyan
docker compose down
if ($LASTEXITCODE -eq 0) { Write-Host " ✓ Conteneurs arrêtés" -ForegroundColor Green }
else { Write-Host " ⚠ L'arrêt des conteneurs a échoué" -ForegroundColor Yellow }

Write-Host "👋 Tout est arrêté" -ForegroundColor Green
