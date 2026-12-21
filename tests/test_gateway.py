"""Gateway tests: a fake TEI and a fake Redis, so no cluster is needed."""
# fake HTTP server for httpx
import httpx
# fixtures and expected errors
import pytest
# Redis in memory, same commands as the real one
import fakeredis.aioredis
# calls the FastAPI app without starting uvicorn
from fastapi.testclient import TestClient

from gateway import main

# what the fake TEI returns: one vector of 384 numbers
VECTOR = [0.5] * 384


@pytest.fixture
def api(monkeypatch):
    """The app with a fake TEI and a fake Redis; api.tei_calls counts the calls to TEI."""
    calls = []

    # the fake TEI: records the request, answers like the real one
    def fake_tei(request):
        calls.append(request)
        return httpx.Response(200, json=[VECTOR])

    # replace the two clients created at import by fakes
    monkeypatch.setattr(main, "client", httpx.AsyncClient(base_url="http://tei", transport=httpx.MockTransport(fake_tei)))
    monkeypatch.setattr(main, "cache", fakeredis.aioredis.FakeRedis())
    with TestClient(main.app) as test_client:
        test_client.tei_calls = calls
        yield test_client


def test_health(api):
    assert api.get("/health").json() == {"status": "ok"}


def test_embed_returns_the_vector(api):
    body = api.post("/embed", json={"text": "bonjour"}).json()
    assert body["embedding"] == VECTOR
    assert body["cached"] is False


def test_second_call_comes_from_the_cache(api):
    api.post("/embed", json={"text": "bonjour"})
    body = api.post("/embed", json={"text": "bonjour"}).json()
    assert body["cached"] is True
    # TEI was called only once
    assert len(api.tei_calls) == 1


def test_whitespace_does_not_change_the_cache_key(api):
    api.post("/embed", json={"text": "bonjour   le monde"})
    body = api.post("/embed", json={"text": "  bonjour le monde "}).json()
    assert body["cached"] is True


def test_without_cache_always_calls_tei_and_writes_nothing(api):
    api.post("/embed", json={"text": "bonjour", "use_cache": False})
    api.post("/embed", json={"text": "bonjour", "use_cache": False})
    assert len(api.tei_calls) == 2
    # then with the cache: nothing was stored, so TEI is called again
    assert api.post("/embed", json={"text": "bonjour"}).json()["cached"] is False


def test_stats_count_requests_and_hits(api):
    api.post("/embed", json={"text": "a"})
    api.post("/embed", json={"text": "a"})
    assert api.get("/stats").json() == {"requests": 2, "cache_hits": 1}


def test_tei_error_gives_a_500(monkeypatch, api):
    # a TEI that fails every time
    failing = httpx.AsyncClient(base_url="http://tei", transport=httpx.MockTransport(lambda r: httpx.Response(503)))
    monkeypatch.setattr(main, "client", failing)
    # no exception raised in the test: we want to see the HTTP response
    client = TestClient(main.app, raise_server_exceptions=False)
    assert client.post("/embed", json={"text": "x", "use_cache": False}).status_code == 500