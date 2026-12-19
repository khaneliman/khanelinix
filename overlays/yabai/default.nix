# audit-package: yabai darwin
# audit-review: Drop when upstream can focus Spaces and move individual windows between them on macOS 27.3.
_: final: prev:
prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isDarwin && prev.stdenv.hostPlatform.isAarch64) {
  # The stock addition loads without Spaces support, and WindowManager rejects bridged moves.
  # https://github.com/asmvik/yabai/issues/2832
  # https://github.com/asmvik/yabai/issues/2853
  yabai = prev.yabai.overrideAttrs (_: {
    version = "7.1.25";
    src = final.fetchFromGitHub {
      owner = "anyrobert";
      repo = "yabai";
      rev = "45aa2df61a39094c58f2ea7a377c146fbb7fa94a";
      hash = "sha256-suV+u4rBIF4U16xDIN5mOuI3lsLab/38eoP2+SOnh4o=";
    };
  });
}
