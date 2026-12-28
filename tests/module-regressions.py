"""Focused module checks without host or flake evaluation.

Run: python3 tests/module-regressions.py /path/to/locked/nixpkgs ignored-scratch-dir
"""

import argparse
import json
import pathlib
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("nixpkgs", type=pathlib.Path)
parser.add_argument("scratch", type=pathlib.Path)
args = parser.parse_args()
root = pathlib.Path(__file__).resolve().parent.parent
args.scratch.mkdir(parents=True, exist_ok=True)
expression = (
    "import (builtins.toPath "
    + json.dumps(str(root / "tests/module-regressions.nix"))
    + ") { nixpkgs = builtins.toPath "
    + json.dumps(str(args.nixpkgs.resolve()))
    + "; }"
)
result = json.loads(
    subprocess.check_output(
        [
            "nix",
            "eval",
            "--impure",
            "--json",
            "--expr",
            expression,
        ],
        text=True,
    )
)
assert len(result["credentials"]) == 64 and all(result["credentials"])
assert len(result["suite"]) == 10 and all(result["suite"])
assert result["wsl"]
assert result["restic"]
assert result["dolphin"] == {
    "enabled": {"emulator": True, "controllers": True},
    "disabled": {"emulator": False, "controllers": False},
}
for mode, greeter in result["lightdm"].items():
    assert greeter["enable"]
    for theme in ("cursor", "icon"):
        custom = mode in (theme, "custom")
        assert greeter[theme] == ("Custom " + theme.title() if custom else "Adwaita")
        assert (
            greeter[theme + "Package"]
            == greeter["customPackage" if custom else "defaultPackage"]
        )
for mode, rendered in result["ssh"].items():
    config = args.scratch / (mode + "-ssh.conf")
    config.write_text(rendered["extraConfig"])
    cases = {
        "linux": ("linux.local", "linux-user", "yes", "10", "2222"),
        "mac": ("mac.local", "mac-user", "yes", "10", "22"),
        "custom": ("custom.example", "custom-user", "yes", "17", "22"),
        "unmatched": ("unmatched", None, "no", "5", "22"),
        "local": ("local", None, "no", "5", "22"),
    }
    if mode == "enabled":
        cases["linux-ts"] = ("linux.fleet.example", "linux-user", "yes", "10", "2222")
        cases["mac-ts"] = ("mac.fleet.example", "mac-user", "yes", "10", "22")
    else:
        cases["linux-ts"] = ("linux-ts", None, "no", "5", "22")
    for host, (hostname, user, forwarding, timeout, port) in cases.items():
        output = subprocess.check_output(
            ["ssh", "-G", "-F", str(config), host], text=True
        )
        effective = dict(line.split(" ", 1) for line in output.splitlines())
        expected = {
            "hostname": hostname,
            "forwardagent": forwarding,
            "connecttimeout": timeout,
            "port": port,
            "addkeystoagent": "true",
            "serveraliveinterval": "30",
            "serveralivecountmax": "2",
            "streamlocalbindunlink": "yes",
        }
        if user:
            expected["user"] = user
        if host in ("linux", "mac", "linux-ts", "mac-ts") and (
            mode == "enabled" or not host.endswith("-ts")
        ):
            expected["addressfamily"] = "inet"
        for name, value in expected.items():
            assert effective[name] == value, (mode, host, name, effective[name], value)
        remote_socket = {
            "linux.local": "/run/user/1002/gnupg/S.gpg-agent",
            "linux.fleet.example": "/run/user/1002/gnupg/S.gpg-agent",
            "mac.local": "/Users/mac-user/.gnupg/S.gpg-agent",
            "mac.fleet.example": "/Users/mac-user/.gnupg/S.gpg-agent",
        }.get(hostname)
        local_dir = (
            "/Users/local test/.gnupg" if mode == "darwin" else "/run/user/1001/gnupg"
        )
        expected_forwards = (
            [f"remoteforward {remote_socket} {local_dir}/S.gpg-agent.extra"]
            if remote_socket and mode != "noExtraSocket"
            else []
        )
        forwards = [
            line for line in output.splitlines() if line.startswith("remoteforward ")
        ]
        assert forwards == expected_forwards, (mode, host, forwards, expected_forwards)
    assert (
        rendered["knownHosts"]["github-ed25519"]["publicKey"]
        == "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"
    )
nixos_enabled = result["t3codeNixos"]["enabled"]
assert nixos_enabled["hasPolicy"]
assert "custom.local" in nixos_enabled["v4Hosts"]
assert "ingest.t3.codes" in nixos_enabled["v4Hosts"]
assert "ingest.t3.codes" in nixos_enabled["v6Hosts"]
enabled_host_lines = [
    line.split() for line in nixos_enabled["hostsFile"].splitlines() if line.strip()
]
assert any(
    parts[0] == "127.0.0.1" and "ingest.t3.codes" in parts[1:]
    for parts in enabled_host_lines
)
assert any(
    parts[0] == "127.0.0.1" and "custom.local" in parts[1:]
    for parts in enabled_host_lines
)
assert any(
    parts[0] == "::1" and "ingest.t3.codes" in parts[1:] for parts in enabled_host_lines
)

nixos_disabled = result["t3codeNixos"]["disabled"]
assert not nixos_disabled["hasPolicy"]
assert "custom.local" in nixos_disabled["v4Hosts"]
assert "ingest.t3.codes" not in nixos_disabled["v4Hosts"]
assert "ingest.t3.codes" not in nixos_disabled["v6Hosts"]
assert "ingest.t3.codes" not in nixos_disabled["hostsFile"]

darwin_enabled = result["t3codeDarwin"]["enabled"]
for needle in (
    'policyDir="/Library/Application Support/T3Code"',
    'policyPath="$policyDir/policy.json"',
    "/Library/Managed Preferences/com.t3tools.t3code.plist",
    "# BEGIN khanelinix t3code",
    "127.0.0.1 ingest.t3.codes",
    "::1 ingest.t3.codes",
    '/usr/bin/install -m 0644 -o root -g wheel "/nix/store/fake-t3code-policy.json" "$policyPath"',
):
    assert needle in darwin_enabled, needle

darwin_disabled = result["t3codeDarwin"]["disabled"]
for forbidden in (
    "127.0.0.1 ingest.t3.codes",
    "::1 ingest.t3.codes",
    "fake-t3code-policy.json",
):
    assert forbidden not in darwin_disabled, forbidden
for needle in (
    'grep -Eq \'"organization"[[:space:]]*:[[:space:]]*"khanelinix"\' "$policyPath"',
    '/bin/rm -f "$policyPath"',
    'if [ "$hasCompleteBlock" = true ]; then',
):
    assert needle in darwin_disabled, needle
print(
    "PASS: 64 credential combinations, 10 suite baselines and overrides, WSL gate, SSH resolutions and GPG sockets, 4 LightDM theme selections, Dolphin enablement, restic backup and check jobs, T3 Code NixOS and Darwin policy/host blocking"
)
