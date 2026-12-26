# audit-package: python3Packages.tinygrad darwin
# audit-review: Drop Darwin test/amd skips once python3Packages.tinygrad passes them with LLVM 23 on Darwin.
# nixpkgs already skips tinygrad's flaky performance tests, but
# test_unsupported_instruction_raises checks wall-clock exit time and can fail
# on a loaded builder.
_: _final: prev: {
  pythonPackagesExtensions = (prev.pythonPackagesExtensions or [ ]) ++ [
    (
      _pythonFinal: pythonPrev:
      prev.lib.optionalAttrs (pythonPrev ? tinygrad) {
        tinygrad = pythonPrev.tinygrad.overridePythonAttrs (
          old:
          let
            disabledDarwinAmdTests = [
              # pytest-xdist worker crashes under LLVM 23 on Darwin
              # (test/amd/test_integration.py)
              "test_matmul_kernel"
              "test_simple_add_kernel"
              # LLVM 23 AMDGPU assembler encoding mismatch on Darwin
              # (test/amd/test_rdna3_asm.py)
              "test_full_program"
            ];
            darwinUpstreamFixed =
              prev.lib.versionOlder "0.14.0" old.version
              || prev.lib.all (t: prev.lib.elem t (old.disabledTests or [ ])) disabledDarwinAmdTests
              || prev.lib.elem "test/amd/test_rdna3_asm.py" (old.disabledTestPaths or [ ]);
          in
          {
            disabledTests =
              (old.disabledTests or [ ])
              ++ [
                # AssertionError: 15.95… not less than 9.0 : should exit in time
                # (test/amd/test_mockgpu_invalid.py, same wall-clock class)
                "test_unsupported_instruction_raises"
              ]
              ++ prev.lib.optionals prev.stdenv.hostPlatform.isDarwin (
                prev.lib.warnIf darwinUpstreamFixed
                  "overlays/tinygrad: upstream nixpkgs updated tinygrad (${old.version}); verify whether Darwin disabledTests workaround can be removed"
                  disabledDarwinAmdTests
              );
          }
        );
      }
    )
  ];
}
