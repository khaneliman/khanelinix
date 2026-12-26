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

  # vmTools: build the initrd with makeInitrdNG so kmod/insmod finds libz.so.1
  # https://github.com/NixOS/nixpkgs/pull/607347
  {
    url = "https://github.com/NixOS/nixpkgs/commit/21508d947231c28e50f6fb6f302aa0b080127aae.patch";
    hash = "sha256-KNPNzGmJFeX1xDVrS0LF5gDoUUcZD02OVLW6qAt4/YE=";
  }
]
