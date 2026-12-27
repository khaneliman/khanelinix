# audit-review: Drop when Avahi echoes only answered questions in legacy unicast replies.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  # Keep clients on stock Avahi. Only the responder needs the smaller question section.
  avahi-legacy-unicast = prev.avahi.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./legacy-questions.patch ];
  });
}
