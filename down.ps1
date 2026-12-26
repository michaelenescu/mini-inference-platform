#Requires -Version 7.3
# Supprime le cluster kind : TEI, passerelle, Redis et Jaeger disparaissent avec lui
# Usage : .\down.ps1
Set-Location $PSScriptRoot

Write-Host "☸  Cluster kind" -ForegroundColor Cyan
kind delete cluster --name inference
if ($LASTEXITCODE -eq 0) { Write-Host " ✓ Cluster supprimé" -ForegroundColor Green }
else { Write-Host " ⚠ La suppression du cluster a échoué" -ForegroundColor Yellow }

Write-Host "👋 Tout est arrêté" -ForegroundColor Green