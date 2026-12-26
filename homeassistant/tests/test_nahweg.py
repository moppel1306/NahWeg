"""Prüft Einrichtung und Weiterleitung gegen einen nachgebauten Server."""

from uuid import uuid4

from aiohttp import web
import pytest

from homeassistant.config_entries import SOURCE_USER
from homeassistant.setup import async_setup_component


@pytest.fixture(autouse=True)
def _custom(enable_custom_integrations, socket_enabled):
    """Integration aus diesem Repository laden, lokale Verbindungen erlauben."""


@pytest.fixture
async def server(aiohttp_server):
    """Nimmt alles an und merkt sich die Aufrufe."""
    calls = []

    async def handle(request):
        calls.append((request.method, request.path, await request.read()))
        return web.Response(status=200, text="ok") if request.path == "/health" else web.Response(status=204)

    app = web.Application(client_max_size=2**21)
    app.router.add_route("*", "/{tail:.*}", handle)
    running = await aiohttp_server(app)
    running.calls = calls
    return running


async def test_flow_and_forwarding(hass, server, hass_client_no_auth):
    assert await async_setup_component(hass, "http", {})
    flow = await hass.config_entries.flow.async_init("nahweg", context={"source": SOURCE_USER})
    bad = await hass.config_entries.flow.async_configure(flow["flow_id"], {"url": "http://127.0.0.1:1"})
    assert bad["errors"] == {"base": "cannot_connect"}
    done = await hass.config_entries.flow.async_configure(flow["flow_id"], {"url": str(server.make_url("/"))})
    assert done["type"] == "create_entry"
    await hass.async_block_till_done()
    server.calls.clear()

    client = await hass_client_no_auth()
    path = f"/v1/journeys/{uuid4()}"
    assert (await client.get("/api/nahweg/health")).status == 200
    assert (await client.put(f"/api/nahweg{path}", data=b"x" * 200_000)).status == 204
    assert (await client.delete(f"/api/nahweg{path}")).status == 204
    assert server.calls == [("GET", "/health", b""), ("PUT", path, b"x" * 200_000), ("DELETE", path, b"")]

    server.calls.clear()
    assert (await client.put(f"/api/nahweg{path}", data=b"x" * 600_000)).status == 413
    assert (await client.delete("/api/nahweg/v1/journeys/..%2F..%2Fhealth")).status in (400, 404)
    assert (await client.get("/api/nahweg/other")).status == 404
    assert server.calls == []

    entry = done["result"]
    assert await hass.config_entries.async_unload(entry.entry_id)
    assert (await client.get("/api/nahweg/health")).status == 503
    assert await hass.config_entries.async_setup(entry.entry_id)
    assert (await client.get("/api/nahweg/health")).status == 200
    await server.close()
    assert (await client.get("/api/nahweg/health")).status == 502
