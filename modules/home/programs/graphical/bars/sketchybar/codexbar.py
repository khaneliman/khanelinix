"""Pass only displayable quota data from CodexBar to SketchyBar."""

import hashlib
import json
import sys

from presentation import provider_name, quota_rows, reset_inventory


def summary(entry):
    provider = entry["provider"]
    identity = f"{provider}\0{entry.get('account') or ''}"
    result = {
        "key": hashlib.sha256(identity.encode()).hexdigest(),
        "name": provider_name(provider),
    }
    usage = entry.get("usage")
    if entry.get("error") or not isinstance(usage, dict):
        return result
    if provider == "antigravity" and (
        entry.get("source") == "offline"
        or usage.get("loginMethod") == "offline"
        or any(
            isinstance(item, dict)
            and item.get("id") == "antigravity-offline-conversations"
            for item in usage.get("extraRateWindows") or []
        )
    ):
        return result

    rows = quota_rows(entry)
    used = [row.used_percent for row in rows if row.used_percent is not None]
    if not used:
        return result
    result["used"] = max(used)
    result["rows"] = [
        {
            "title": row.title,
            "value": row.value,
            "reset": row.exact_reset if row.exact_reset != "Unknown" else row.reset,
        }
        for row in rows
    ]
    credits = reset_inventory(usage, provider=provider)
    if credits and credits[0] != "Unavailable":
        result["credits"] = credits[0]
    return result


def providers():
    try:
        entries = json.load(sys.stdin)
    except ValueError:
        sys.exit(1)
    if not isinstance(entries, list):
        sys.exit(1)
    return [
        summary(entry)
        for entry in entries
        if isinstance(entry, dict) and isinstance(entry.get("provider"), str)
    ]


if __name__ == "__main__":
    print(json.dumps(providers(), ensure_ascii=False))
