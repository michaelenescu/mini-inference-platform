#Requires -Version 7.3
# Arrête la passerelle, supprime le cluster kind et arrête les conteneurs Compose
# Usage : .\down.ps1
# Pas d'arrêt sur erreur : on veut tout arrêter, même si une étape échoue
Set-Location $PSScriptRoot

$GatewayPort = 8001

Write-Host "1/3 Passerelle" -ForegroundColor Cyan
$conn = Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue
if ($conn) {
    Stop-Process -Id $conn.OwningProcess
    Write-Host "Passerelle arrêtée"
} else {
    Write-Host "La passerelle ne tournait pas"
}

Write-Host "2/3 Cluster kind" -ForegroundColor Cyan
kind delete cluster --name inference

Write-Host "3/3 Conteneurs Compose" -ForegroundColor Cyan
docker compose down

Write-Host "Tout est arrêté" -ForegroundColor Green
