#Requires -Version 7.3
# Runs the same gateway code in a Linux container, on port 8002, next to the Windows one on 8001
# Usage : .\gateway-linux.ps1   then, in another terminal:
#         .\bench.ps1 -Modes without_cache -Replicas 1 -Gateway http://localhost:8002
# In Jaeger: service "gateway", tag gateway.runtime=linux
Set-Location $PSScriptRoot

# Libraries installed in the container: the gateway's own, plus OpenTelemetry for the traces
$packages = "fastapi uvicorn httpx redis " +
    "opentelemetry-sdk opentelemetry-exporter-otlp-proto-http " +
    "opentelemetry-instrumentation-fastapi opentelemetry-instrumentation-httpx opentelemetry-instrumentation-redis"

# A container left over from an earlier run would block the name: remove it first
docker rm -f gateway-linux 2>$null | Out-Null

# host.docker.internal = your PC seen from the container: kind's port 30080, Redis's 6379 and Jaeger's 4318 are there
docker run --rm --name gateway-linux -p 8002:8000 -v "${PWD}:/app" -w /app `
    -e TEI_URL=http://host.docker.internal:30080 `
    -e REDIS_URL=redis://host.docker.internal:6379 `
    -e OTLP_ENDPOINT=http://host.docker.internal:4318/v1/traces `
    -e OTEL_TRACES_SAMPLER=traceidratio `
    -e OTEL_TRACES_SAMPLER_ARG=0.1 `
    -e OTEL_RESOURCE_ATTRIBUTES=gateway.runtime=linux `
    python:3.10-slim `
    sh -c "pip install -q --root-user-action=ignore --disable-pip-version-check $packages && uvicorn gateway.main:app --host 0.0.0.0 --port 8000 --no-access-log"
