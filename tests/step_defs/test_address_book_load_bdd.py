"""pytest-bdd bindings for address-book.feature (CI functional subset)."""

from __future__ import annotations

import asyncio
import json
import socket
from collections.abc import Generator
from pathlib import Path

import pytest
import websockets
from pytest_bdd import given, parsers, scenario, then, when

from xmpp_p2p_chat.common.config import load_config
from xmpp_p2p_chat.connection_service.service import ConnectionService

FEATURE = "../../features/address-book.feature"


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


@pytest.fixture
def bdd_loop() -> Generator[asyncio.AbstractEventLoop, None, None]:
    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)
    yield loop
    loop.run_until_complete(asyncio.sleep(0))
    pending = asyncio.all_tasks(loop)
    for task in pending:
        task.cancel()
    if pending:
        loop.run_until_complete(asyncio.gather(*pending, return_exceptions=True))
    loop.close()


@pytest.fixture
def bdd_context(tmp_path: Path, bdd_loop: asyncio.AbstractEventLoop) -> dict:
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    api_port = _free_port()
    p2p_port = _free_port()
    config_file = tmp_path / "config.toml"
    config_file.write_text(
        f"""
[data]
directory = "{data_dir}"
import_bundled_if_empty = false

[connection]
api_host = "127.0.0.1"
api_port = {api_port}

[p2p]
listen_host = "127.0.0.1"
listen_port = {p2p_port}
mdns_enabled = false

[ui]
serve_web = false

[xmpp]
jid = ""
password = ""
""",
        encoding="utf-8",
    )
    ctx = {
        "loop": bdd_loop,
        "data_dir": data_dir,
        "config_file": config_file,
        "api_port": api_port,
        "service": None,
        "load_error": None,
        "seeded_contacts": [],
    }

    yield ctx
    svc = ctx.get("service")
    if svc is not None:
        bdd_loop.run_until_complete(svc.shutdown())


async def _rpc(port: int, method: str, params: dict | None = None) -> dict:
    uri = f"ws://127.0.0.1:{port}/rpc"
    async with websockets.connect(uri) as ws:
        await ws.send(
            json.dumps(
                {"jsonrpc": "2.0", "id": "bdd", "method": method, "params": params or {}}
            )
        )
        raw = await asyncio.wait_for(ws.recv(), timeout=5)
        return json.loads(raw)


@scenario(
    FEATURE,
    "Successful load of primary address book on service start",
)
def test_successful_load_primary_address_book():
    """Bound for CI functional job."""


@given(
    parsers.parse(
        "the configured data directory contains a valid addressbook.json with one or more contacts"
    )
)
def given_valid_addressbook(bdd_context: dict) -> None:
    contacts = [
        {
            "id": "bob",
            "jid": "bob@localhost",
            "name": "Bob",
            "preferred_transport": "xmpp-server",
        }
    ]
    bdd_context["seeded_contacts"] = contacts
    book = bdd_context["data_dir"] / "addressbook.json"
    book.write_text(json.dumps(contacts), encoding="utf-8")


@when("the Connection Service starts")
def when_connection_service_starts(bdd_context: dict) -> None:
    loop = bdd_context["loop"]

    async def _start() -> None:
        try:
            cfg = load_config(bdd_context["config_file"])
            svc = ConnectionService(cfg)
            await svc.start()
            bdd_context["service"] = svc
        except Exception as exc:  # noqa: BLE001 — surfaced in Then step
            bdd_context["load_error"] = exc

    loop.run_until_complete(_start())


@then("the service parses the file without error")
def then_parses_without_error(bdd_context: dict) -> None:
    assert bdd_context["load_error"] is None
    assert bdd_context["service"] is not None


@then("addressbook.list returns the full contact list")
def then_list_returns_contacts(bdd_context: dict) -> None:
    loop = bdd_context["loop"]

    async def _check() -> None:
        port = bdd_context["api_port"]
        result = await _rpc(port, "addressbook.list")
        assert "result" in result
        ids = {c["id"] for c in result["result"]["contacts"]}
        expected = {c["id"] for c in bdd_context["seeded_contacts"]}
        assert ids == expected

    loop.run_until_complete(_check())


@then("addressbook.status reports contact_count matching the loaded contacts")
def then_status_contact_count(bdd_context: dict) -> None:
    loop = bdd_context["loop"]

    async def _check() -> None:
        port = bdd_context["api_port"]
        result = await _rpc(port, "addressbook.status")
        status = result["result"]
        assert status["contact_count"] == len(bdd_context["seeded_contacts"])

    loop.run_until_complete(_check())