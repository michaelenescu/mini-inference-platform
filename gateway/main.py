# hash functions: SHA-256 for the cache key
import hashlib
# read environment variables
import os
# precise stopwatch to time the calls to TEI
import time


# HTTP client to call TEI
import httpx
# JSON written in Rust: several times faster than the json module
import orjson
# asynchronous Redis client, renamed "redis"
import redis.asyncio as redis
# the web framework that defines the routes
from fastapi import FastAPI
# raw HTTP response: we give it bytes already encoded by orjson
from fastapi.responses import Response
# base class that validates incoming JSON
from pydantic import BaseModel
# tracing setup, kept in its own file
from gateway.telemetry import setup_tracing


# TEI's address, NodePort by default
TEI_URL = os.getenv("TEI_URL", "http://127.0.0.1:30080")
# Redis's address
REDIS_URL = os.getenv("REDIS_URL", "redis://127.0.0.1:6379")
# name of the served model, used in the cache key
MODEL_ID = os.getenv("MODEL_ID", "BAAI/bge-small-en-v1.5")
# cache lifetime in seconds, text converted to int
CACHE_TTL_SECONDS = int(os.getenv("CACHE_TTL_SECONDS", "3600"))

# the web application started by uvicorn
app = FastAPI(title="Inference gateway")
# send one trace per request to Jaeger
setup_tracing(app)

# Redis client, connects on the first command
cache = redis.from_url(REDIS_URL)

# shared HTTP client for TEI, 30 s timeout
client = httpx.AsyncClient(base_url=TEI_URL, timeout=30, limits=httpx.Limits(max_connections=100, max_keepalive_connections=100))

# shape of the JSON accepted by /embed
class EmbedRequest(BaseModel):
    # required field: the text to embed
    text: str
    # optional field: use the cache, true by default
    use_cache: bool = True

# takes text, returns cleaned text
def normalize(text: str) -> str:
    """Trim the text and collapse repeated whitespace, without changing its meaning."""
    # split on any whitespace, rejoin with single spaces
    return " ".join(text.split())

# takes text, returns its Redis key
def cache_key(text: str) -> str:
    """The model id is part of the key: changing models never returns stale vectors."""
    # 64-character fingerprint of the text
    digest = hashlib.sha256(text.encode("utf-8")).hexdigest()
    # key "emb:<model>:<fingerprint>"
    return f"emb:{MODEL_ID}:{digest}"

# takes a dict, returns an HTTP response encoded by orjson
def json_response(payload: dict) -> Response:
    """Skip FastAPI's own JSON encoder, much slower on a list of 384 numbers."""
    return Response(content=orjson.dumps(payload), media_type="application/json")


@app.get("/health")
async def health():
    return {"status": "ok"}

@app.get("/stats")
async def get_stats():
    # both counters in one Redis round trip; None if never incremented
    requests, hits = await cache.mget("stats:requests", "stats:cache_hits")
    return {"requests": int(requests or 0), "cache_hits": int(hits or 0)}

# What to do on routing to embed
@app.post("/embed")
async def embed(req: EmbedRequest):
    # counter shared by every worker and every pod, unlike a Python dict
    await cache.incr("stats:requests")
    text = normalize(req.text)
    key = cache_key(text)

    # try to get from cache
    if req.use_cache:
        hit = await cache.get(key)
        # if has a cached value return it
        if hit is not None:
            await cache.incr("stats:cache_hits")
            return json_response({"embedding": orjson.loads(hit), "cached": True})

    t0 = time.perf_counter()
    # embed with tei
    r = await client.post("/embed", json={"inputs": text})
    # Stop if there is an error messages so 4xx or 5xx
    r.raise_for_status()
    # decode TEI's bytes directly, without going through r.json()
    vector = orjson.loads(r.content)[0]
    # Performance rounded to 1 decimal
    model_ms = round((time.perf_counter() - t0) * 1000, 1)

    # fill the cache only when the caller uses it
    if req.use_cache:
        await cache.set(key, orjson.dumps(vector), ex=CACHE_TTL_SECONDS)
    return json_response({"embedding": vector, "cached": False, "model_ms": model_ms})