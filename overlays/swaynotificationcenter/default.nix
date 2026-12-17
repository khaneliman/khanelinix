# audit-package: swaynotificationcenter linux
# audit-review: Drop once PulseDaemon removes volume operations through the iterator.
_: _final: prev: {
  swaynotificationcenter = prev.swaynotificationcenter.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./volume-operations.patch ];
  });
}
