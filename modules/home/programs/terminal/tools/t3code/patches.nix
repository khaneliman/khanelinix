[
  # Fork bf5a88adca: split @dnd-kit into its own vendor chunk. Upstream now lazy-loads the drawer.
  ./perf-vendor-dnd-kit-chunk.patch
  # Fork 9d8723a7ca: check editors concurrently; upstream resolves each editor's aliases.
  ./perf-concurrent-command-resolution.patch
  # Upstream owns #16716 host-folder browsing; retain path-joining and drag-mention tests.
  ./host-folder-links.patch
  # Local: tok/s of model time per run, for comparing providers and models.
  ./turn-output-rate.patch
  # Local: the Nix-managed agy binaryPath skips the managed-runtime model refresh.
  ./antigravity-binary-refresh.patch
]
