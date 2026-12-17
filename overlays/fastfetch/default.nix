_: _final: prev: {
  fastfetch-unwrapped = prev.fastfetch-unwrapped.overrideAttrs (old: {
    # Key the Nix package-count cache on each profile's store path. Upstream
    # runs `nix-store --query --hash` once per profile to check the cache,
    # which costs every shell start about 170 ms.
    patches = (old.patches or [ ]) ++ [ ./nix-count-cache-key.patch ];
  });
}
