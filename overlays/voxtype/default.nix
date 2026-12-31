# audit-package: voxtype-onnx linux
# audit-review: Verify the streaming and learning changes and the Cargo inputs separately; matching the source tag is not enough.
_: final: prev: {
  voxtype-onnx = prev.voxtype-onnx.overrideAttrs (
    finalAttrs: old:
    let
      # Nemotron cache-aware streaming: https://github.com/peteonrails/voxtype/pull/699
      nemotronPatches = [
        (final.fetchpatch2 {
          name = "voxtype-nemotron-streaming.patch";
          url = "https://github.com/peteonrails/voxtype/commit/5522f32768bd90c0ebcdbb3111c9a0d72070fb6e.patch";
          hash = "sha256-UZXLg7+4VQ3jGO8oLSCRl7OYtjpVjCgz2nf3UYHm8GM=";
        })
        (final.fetchpatch2 {
          name = "voxtype-nemotron-integration.patch";
          url = "https://github.com/peteonrails/voxtype/commit/2e1aa958c1cedc35f8139b14799f620a61b03757.patch";
          hash = "sha256-CTxgOlNB4B1TSW66MbKEUVyEfehw8oU6NtUublEyH8Q=";
        })
      ];
    in
    {
      version = "1.1.0";

      src = final.fetchFromGitHub {
        owner = "peteonrails";
        repo = "voxtype";
        tag = "v${finalAttrs.version}";
        hash = "sha256-zw7Up84IdNv6p8Ae7VnBDuCC/smYHCpMB7C2aN1ZXyc=";
      };

      patches =
        (old.patches or [ ])
        ++ nemotronPatches
        ++ [
          ./patches/streaming-session-hooks.patch
          # Type the tail the backend drains after stop, within one second.
          ./patches/streaming-finish.patch
          # Apply [text] replacements to streamed partials, holding back only
          # words that could still start a replacement.
          ./patches/streaming-replacements.patch
          # `voxtype learn`, minus its authors line: https://github.com/peteonrails/voxtype/pull/668
          (final.fetchpatch2 {
            name = "voxtype-learn.patch";
            url = "https://github.com/peteonrails/voxtype/commit/9dc192fa2b458a857cfc9e800e5e2653a3f2ff40.patch";
            excludes = [ "Cargo.toml" ];
            hash = "sha256-UklfP6t72GwsDzszo1Ahep6dHH5SvgbeU3fK77nFqzY=";
          })
          # Learn into a writable state file the daemon rereads per session,
          # since the generated config.toml is read-only.
          ./patches/learned-replacements.patch
          # `[profiles.<name>] streaming = false` records that profile in
          # batch, so its post-process command sees the whole transcript.
          ./patches/profile-batch.patch
        ];

      # The lockfile includes both the inherited Cargo patches and our patches,
      # plus security updates upstream's release does not carry. Dependabot
      # cannot update it without a Cargo.toml, so refresh it with `cargo update`
      # in the patched source.
      postPatch = (old.postPatch or "") + ''
        cp ${./Cargo.lock} Cargo.lock
      '';
      cargoDeps = final.rustPlatform.importCargoLock {
        lockFile = ./Cargo.lock;
      };

      # Build the GTK4 on-screen overlay, the daemon's default frontend.
      # Without it the daemon falls back to Quickshell files that are not
      # installed, and gives up on the overlay.
      # buildRustPackage copies buildFeatures into these before overrideAttrs
      # runs, so extend the copies it actually builds and tests with.
      cargoBuildFeatures = (old.cargoBuildFeatures or [ ]) ++ [ "osd-gtk4" ];
      cargoCheckFeatures = (old.cargoCheckFeatures or [ ]) ++ [ "osd-gtk4" ];

      # The Quickshell overlay launcher looks for its QML under /usr/share and
      # needs `qs` and the audio bridge on PATH.
      postInstall = (old.postInstall or "") + ''
        cp -r quickshell $out/share/voxtype/quickshell
        wrapProgram $out/bin/voxtype-osd-quickshell \
          --set-default VOXTYPE_OSD_QML_PATH $out/share/voxtype/quickshell \
          --prefix PATH : ${final.lib.makeBinPath [ final.quickshell ]}:$out/bin
      '';

      # nixpkgs' cargo setup hook links onig_sys and libsqlite3-sys against
      # system libraries.
      buildInputs = (old.buildInputs or [ ]) ++ [
        final.gtk4
        final.gtk4-layer-shell
        final.oniguruma
        final.sqlite
      ];
    }
  );
}
