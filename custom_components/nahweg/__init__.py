"""Macht den NahWeg-Server über die Adresse von Home Assistant erreichbar.

Offen sind nur die drei Aufrufe, die die iPhone-App braucht. Sie kommen ohne
Anmeldung aus; die zufällige Kennung im Pfad schützt den einzelnen Auftrag.
"""

from __future__ import annotations

from uuid import UUID

from aiohttp import ClientError, ClientTimeout, web

from homeassistant.components.http import HomeAssistantView
from homeassistant.config_entries import ConfigEntry
from homeassistant.const import CONF_URL
from homeassistant.core import HomeAssistant
from homeassistant.helpers.aiohttp_client import async_get_clientsession

from .const import DOMAIN

MAX_BODY = 512 * 1024
TIMEOUT = ClientTimeout(total=15)


async def async_setup_entry(hass: HomeAssistant, entry: ConfigEntry) -> bool:
    """Weiterleitung einschalten."""
    # Routen lassen sich in Home Assistant nicht wieder entfernen, daher nur einmal anlegen.
    if DOMAIN not in hass.data:
        hass.http.register_view(HealthView)
        hass.http.register_view(JourneyView)
    hass.data[DOMAIN] = entry.data[CONF_URL]
    return True


async def async_unload_entry(hass: HomeAssistant, entry: ConfigEntry) -> bool:
    """Weiterleitung ausschalten."""
    hass.data[DOMAIN] = None
    return True


async def _forward(request: web.Request, path: str, body: bytes | None = None) -> web.Response:
    hass: HomeAssistant = request.app["hass"]
    if (base := hass.data.get(DOMAIN)) is None:
        return web.Response(status=503)
    try:
        async with async_get_clientsession(hass).request(
            request.method, f"{base}/{path}", data=body, timeout=TIMEOUT, allow_redirects=False
        ) as response:
            return web.Response(status=response.status, text=(await response.text())[:200])
    except (ClientError, TimeoutError):
        return web.Response(status=502)


class HealthView(HomeAssistantView):
    """Zustand des Servers."""

    url = "/api/nahweg/health"
    name = "api:nahweg:health"
    requires_auth = False

    async def get(self, request: web.Request) -> web.Response:
        """Zustand abfragen."""
        return await _forward(request, "health")


class JourneyView(HomeAssistantView):
    """Verbindung an- und abmelden."""

    url = "/api/nahweg/v1/journeys/{journey_id}"
    name = "api:nahweg:journey"
    requires_auth = False

    async def put(self, request: web.Request, journey_id: str) -> web.Response:
        """Verbindung anmelden oder ändern."""
        body = await request.content.read(MAX_BODY + 1)
        while len(body) <= MAX_BODY and (chunk := await request.content.read(MAX_BODY + 1)):
            body += chunk
        if len(body) > MAX_BODY:
            return web.Response(status=413)
        return await self._send(request, journey_id, body)

    async def delete(self, request: web.Request, journey_id: str) -> web.Response:
        """Verbindung abmelden."""
        return await self._send(request, journey_id, None)

    async def _send(self, request: web.Request, journey_id: str, body: bytes | None) -> web.Response:
        try:
            journey = UUID(journey_id)
        except ValueError:
            return web.Response(status=400)
        return await _forward(request, f"v1/journeys/{journey}", body)
