#Requires -Version 7.3
# Re-downloads from Jaeger the traces of today's tests listed in results/runs.csv
# (useful if bench.ps1 couldn't save them). Jaeger must not have been restarted since.
# Usage : .\fetch-traces.ps1
Set-Location $PSScriptRoot
$today = Get-Date -Format "yyyy-MM-dd"
$iso = { param($d) ([DateTimeOffset]$d).UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ssZ") }
Import-Csv results/runs.csv | Where-Object { $_.start -like "$today*" } | ForEach-Object {
    # the cluster gateway has its own name in Jaeger
    $service = if ($_.csv_prefix -like "*_k8s_*") { "gateway-k8s" } else { "gateway" }
    $start = [datetime]$_.start
    $end = ([datetime]$_.end).AddSeconds(5)
    $url = "http://localhost:16686/api/v3/traces?query.service_name=$service" +
        "&query.start_time_min=$(& $iso $start)&query.start_time_max=$(& $iso $end)&query.search_depth=5000"
    $out = "$($_.csv_prefix)_traces.json"
    $status = curl.exe -s -w "%{http_code}" -o $out $url
    Write-Host "$status  $out  ($service)"
}
