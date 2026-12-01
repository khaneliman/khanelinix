[
  # Fork bf5a88adca, including both drawer entry points and vendor chunking.
  ./perf-lazy-load-terminal-drawer.patch
  # Fork 9d8723a7ca: check editors concurrently; upstream resolves each editor's aliases.
  ./perf-concurrent-command-resolution.patch
  # Upstream owns #16716 host-folder browsing; retain path-joining and drag-mention tests.
  ./host-folder-links.patch
  # Local: tok/s of model time per run, for comparing providers and models.
  ./turn-output-rate.patch
]
