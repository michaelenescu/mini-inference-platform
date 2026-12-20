#Requires -Version 7.3
# Load test straight on TEI (no gateway), 1 then 4 replicas
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
# Date and time in the file names: two runs on the same day no longer overwrite each other
$Date = Get-Date -Format "yyyy-MM-dd_HHmm"
New-Item -ItemType Directory -Force results/tei_direct | Out-Null

kubectl scale deploy/tei --replicas=1
kubectl rollout status deploy/tei
.venv\Scripts\locust.exe -f bench/locustfile_tei_direct.py --host http://localhost:30080 --headless -u 50 -r 50 -t 1m --csv results/tei_direct/${Date}_1replicas --only-summary

# 4 replicas
kubectl scale deploy/tei --replicas=4
kubectl rollout status deploy/tei
.venv\Scripts\locust.exe -f bench/locustfile_tei_direct.py --host http://localhost:30080 --headless -u 50 -r 50 -t 1m --csv results/tei_direct/${Date}_4replicas --only-summary