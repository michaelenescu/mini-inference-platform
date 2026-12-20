# Sets up tracing on startup. Doesn't mesure anything by itself.

# read the Jaeger address from the environment
import os

# the global entry point of OpenTelemetry
from opentelemetry import trace
# describes who sends the traces: the service name shown in Jaeger
from opentelemetry.sdk.resources import Resource
# creates spans and hands them to the processors
from opentelemetry.sdk.trace import TracerProvider
# sends finished spans in batches, in the background
from opentelemetry.sdk.trace.export import BatchSpanProcessor
# sends the batches to Jaeger over OTLP/HTTP
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
# automatic spans for the three libraries the gateway uses
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.instrumentation.httpx import HTTPXClientInstrumentor
from opentelemetry.instrumentation.redis import RedisInstrumentor

# Jaeger's OTLP/HTTP address
OTLP_ENDPOINT = os.getenv("OTLP_ENDPOINT", "http://127.0.0.1:4318/v1/traces")

def setup_tracing(app):
    """Turn on tracing for FastAPI, httpx and Redis, and send the traces to Jaeger."""
    # service name shown in Jaeger: "gateway" by default, "gateway-k8s" for the pod in the cluster
    service_name = os.getenv("OTEL_SERVICE_NAME", "gateway")
    provider = TracerProvider(resource=Resource.create({"service.name": service_name}))
    # spans are sent in batches, off the request path
    provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter(endpoint=OTLP_ENDPOINT)))
    # make it the provider that every library uses
    trace.set_tracer_provider(provider)
    # one span per httpx call and per Redis command
    HTTPXClientInstrumentor().instrument()
    RedisInstrumentor().instrument()
    # one span per request received by this FastAPI app
    FastAPIInstrumentor.instrument_app(app)