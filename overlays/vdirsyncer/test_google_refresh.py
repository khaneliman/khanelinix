import json
import time

import pytest
from aioresponses import aioresponses
from vdirsyncer.storage.google import REFRESH_URL, GoogleCalendarStorage
from yarl import URL


@pytest.mark.asyncio
@pytest.mark.parametrize(
    "remaining, expected", [(5, "fresh"), (300, "cached"), (-10, "fresh")]
)
async def test_calendar_refresh(tmp_path, aio_connector, remaining, expected):
    path = tmp_path / "token"
    token = {
        "access_token": "cached",
        "refresh_token": "refresh",
        "expires_at": time.time() + remaining,
    }
    path.write_text(json.dumps(token))
    session = GoogleCalendarStorage.session_class(
        str(path), "id", "secret", connector=aio_connector
    )
    with aioresponses() as server:
        server.post(REFRESH_URL, payload={"access_token": "fresh", "expires_in": 3600})
        server.add(session.url, method="PROPFIND", status=207, repeat=True)
        for _ in range(2):
            await session.request("PROPFIND", "")

        requests = server.requests["PROPFIND", URL(session.url)]
        assert [r.kwargs["headers"]["Authorization"] for r in requests] == [
            f"Bearer {expected}"
        ] * 2

    saved = json.loads(path.read_text())
    assert saved["access_token"] == expected
    assert saved["refresh_token"] == "refresh"
    if expected == "cached":
        assert saved == token
