_: [
  # Accepted entries:
  #
  # {
  #   url = "https://github.com/NixOS/nixpkgs/pull/123.patch";
  #   hash = "sha256-...";
  #
  #   # Optional; defaults to "fetchpatch2".
  #   fetcher = "fetchpatch";
  #
  #   # Optional; extra attributes pass through to selected fetcher.
  #   stripLen = 1;
  # }
  #
  # ./local.patch
  #
  # <patch derivation>

  # t3code: use nixpkgs Chromium for browser previews until nixos-unstable picks it up
  # https://github.com/NixOS/nixpkgs/pull/582335
  {
    url = "https://github.com/NixOS/nixpkgs/commit/e65cffc5391bd40bc59cfeacda7fc973a1c64388.patch";
    hash = "sha256-PXRS5o6Tz0onKmpWSoqR3w0kFd6QU8Oz9jZsHqP8Wow=";
  }
]
