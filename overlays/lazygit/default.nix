_: final: prev: {
  lazygit = prev.lazygit.overrideAttrs (
    finalAttrs: old:
    {
      # Ctrl+X clears only the focused commit field, including multiline bodies.
      patches = (old.patches or [ ]) ++ [ ./clear-commit-field.patch ];
      preCheck = (old.preCheck or "") + ''
        go test ./pkg/gui -run '^TestClearCommitField$' -v
      '';
    }
    // final.lib.optionalAttrs (final.lib.versionOlder old.version "0.69.0") {
      version = "0.69.0";
      src = final.fetchFromGitHub {
        owner = "jesseduffield";
        repo = "lazygit";
        tag = "v${finalAttrs.version}";
        hash = "sha256-/Q3rI0vrPCjG4s8tEGkwrOjGQ/816LqpPdVGRKhTEV8=";
      };
    }
  );
}
