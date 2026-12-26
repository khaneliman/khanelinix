# audit-package: llama-cpp linux
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/605331.
_: _final: prev:
let
  # Refs pinned in upstream ggml/src/ggml-vulkan/cmake/shaderc/sources.json.
  shadercSrc = prev.fetchFromGitHub {
    owner = "google";
    repo = "shaderc";
    rev = "b64fd42c4a2a9d501c47aca5d3571f7673a5e9cc";
    hash = "sha256-T9+bpLgBQc3XmyMKL3l2Us6ZJ2d7LZJL/FpSCgA3OfE=";
  };
  glslangSrc = prev.fetchFromGitHub {
    owner = "KhronosGroup";
    repo = "glslang";
    rev = "e1b562a8bed273a02f30b59b66a5d499793cede5";
    hash = "sha256-Dg51nelPWj19Ug1Eo2NFerDoSxEB0mo8VWsRWkNgcn8=";
  };
  spirvToolsSrc = prev.fetchFromGitHub {
    owner = "KhronosGroup";
    repo = "SPIRV-Tools";
    rev = "ef96ed763b43b59b33b31b362f09a02b729fa1c9";
    hash = "sha256-EYMtZe3gcskWKgJ1VTS89poc/RyuzmcnJiOys5qfrwU=";
  };
  spirvHeadersSrc = prev.fetchFromGitHub {
    owner = "KhronosGroup";
    repo = "SPIRV-Headers";
    rev = "04fd3caa1e8267e4d95c806cad901181728e1006";
    hash = "sha256-RFOwYoGsiGKwUWQqhq2cruLM5oZZPALShn2cR7aUwGw=";
  };
  shadercDeps = prev.runCommand "llama-cpp-shaderc-deps" { } ''
    mkdir -p $out/third_party
    cp -r ${shadercSrc}/* $out/
    chmod -R +w $out
    ln -s ${glslangSrc} $out/third_party/glslang
    ln -s ${spirvToolsSrc} $out/third_party/spirv-tools
    ln -s ${spirvHeadersSrc} $out/third_party/spirv-headers
  '';
in
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  llama-cpp = prev.llama-cpp.overrideAttrs (
    old:
    let
      vulkanFlag = prev.lib.cmakeBool "GGML_VULKAN" true;
      usesVulkan = prev.lib.any (
        f:
        f == vulkanFlag
        || prev.lib.hasInfix "GGML_VULKAN:BOOL=TRUE" (toString f)
        || prev.lib.hasInfix "GGML_VULKAN=ON" (toString f)
      ) (old.cmakeFlags or [ ]);
      hasShadercSourceDir = prev.lib.any (
        f: prev.lib.hasInfix "GGML_VULKAN_SHADERC_SOURCE_DIR" (toString f)
      ) (old.cmakeFlags or [ ]);
    in
    {
      cmakeFlags =
        if usesVulkan then
          prev.lib.warnIf (hasShadercSourceDir || prev.lib.versionOlder "1.2.0" old.version)
            "overlays/llama-cpp: upstream nixpkgs updated llama-cpp (nixpkgs#605331); verify whether shadercDeps overlay can be removed"
            (
              (old.cmakeFlags or [ ])
              ++ [
                (prev.lib.cmakeFeature "GGML_VULKAN_SHADERC_SOURCE_DIR" shadercDeps.outPath)
              ]
            )
        else
          (old.cmakeFlags or [ ]);
    }
  );
}
