"""Einrichtung über die Oberfläche."""

from __future__ import annotations

from typing import Any

from aiohttp import ClientError, ClientTimeout
import voluptuous as vol

from homeassistant.config_entries import ConfigFlow, ConfigFlowResult
from homeassistant.const import CONF_URL
from homeassistant.helpers.aiohttp_client import async_get_clientsession

from .const import DEFAULT_URL, DOMAIN


class NahWegConfigFlow(ConfigFlow, domain=DOMAIN):
    """Fragt die interne Adresse des Servers ab."""

    async def async_step_user(self, user_input: dict[str, Any] | None = None) -> ConfigFlowResult:
        """Adresse prüfen und speichern."""
        errors = {}
        if user_input is not None:
            url = user_input[CONF_URL].strip().rstrip("/")
            if await self._is_reachable(url):
                return self.async_create_entry(title="NahWeg-Server", data={CONF_URL: url})
            errors["base"] = "cannot_connect"
        default = (user_input or {}).get(CONF_URL, DEFAULT_URL)
        return self.async_show_form(
            step_id="user",
            data_schema=vol.Schema({vol.Required(CONF_URL, default=default): str}),
            errors=errors,
        )

    async def _is_reachable(self, url: str) -> bool:
        try:
            async with async_get_clientsession(self.hass).get(
                f"{url}/health", timeout=ClientTimeout(total=10)
            ) as response:
                return response.status == 200 and (await response.text()).startswith("ok")
        except (ClientError, TimeoutError, ValueError):
            return False
