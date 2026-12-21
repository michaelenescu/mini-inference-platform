#Requires -Version 7.3
# Checks the code with ruff, then runs the gateway tests with pytest (fake TEI and fake Redis, no cluster needed)
# Usage : .\test.ps1              (check + tests)
#         .\test.ps1 -Install     (installs requirements-dev.txt in the .venv first)
param(
    # install or update pytest, fakeredis and ruff before running
    [switch]$Install
)
Set-Location $PSScriptRoot

# Tools of the project's .venv, called directly: no need to activate it
$Python = ".venv\Scripts\python.exe"

if ($Install) {
    Write-Host "📦 Outils de test" -ForegroundColor Cyan
    & $Python -m pip install -q -r requirements-dev.txt
    if ($LASTEXITCODE -ne 0) { Write-Host " ✗ Installation échouée" -ForegroundColor Red; exit 1 }
    Write-Host " ✓ pytest, fakeredis et ruff installés" -ForegroundColor Green
}

if (-not (Test-Path tests)) {
    Write-Host " ✗ Pas de dossier tests/ : crée tests/test_gateway.py (étape 2.2 du guide)" -ForegroundColor Red
    exit 1
}

# No traces sent to Jaeger during the tests
$env:OTEL_TRACES_SAMPLER = "always_off"

Write-Host "🔍 1/2 Vérification du code (ruff)" -ForegroundColor Cyan
# E9 = syntax errors, F = unknown names, unused imports...; import order is not checked
& $Python -m ruff check --select E9,F gateway tests
$ruffCode = $LASTEXITCODE
if ($ruffCode -eq 0) { Write-Host " ✓ Code propre" -ForegroundColor Green }
else { Write-Host " ✗ ruff a trouvé des erreurs (voir ci-dessus)" -ForegroundColor Red }

Write-Host "🧪 2/2 Tests (pytest)" -ForegroundColor Cyan
& $Python -m pytest -q
$pytestCode = $LASTEXITCODE
if ($pytestCode -eq 0) { Write-Host " ✓ Tous les tests passent" -ForegroundColor Green }
else { Write-Host " ✗ Des tests échouent (voir ci-dessus)" -ForegroundColor Red }

# Non-zero exit code if anything failed, like the CI
if ($ruffCode -ne 0 -or $pytestCode -ne 0) { exit 1 }
Write-Host "🎉 Prêt à pousser" -ForegroundColor Green
