{
  lib,
  fetchFromGitHub,
  rustPlatform,
  ...
}:
rustPlatform.buildRustPackage {
  pname = "jj-hunk-tool";
  version = "0-unstable-2026-11-29";

  src = fetchFromGitHub {
    owner = "mvzink";
    repo = "jj-hunk-tool";
    rev = "291c406ee06e48ce09140ff5668033244ed8ad50";
    hash = "sha256-US7SLt9dSypWPbd1BCRs6+IUXtyryJnNv9tl67iI9C4=";
  };

  cargoHash = "sha256-JKfV6Ml6W/j0YbQSVzIwHi9z0kKGEhAlqr+oZvdMh4Q=";

  # FIXME: upstream integration tests depend on a richer local jj/git environment and
  # fail in nix sandboxed builds; disable checks to keep install working.
  doCheck = false;

  meta = {
    description = "Hunk-level Jujutsu tooling for AI-assisted workflows";
    homepage = "https://github.com/mvzink/jj-hunk-tool";
    changelog = "https://github.com/mvzink/jj-hunk-tool/commits/main";
    license = lib.licenses.mit;
    platforms = lib.platforms.all;
    maintainers = with lib.maintainers; [ khaneliman ];
    mainProgram = "jj-hunk-tool";
    sourceProvenance = [ lib.sourceTypes.fromSource ];
  };
}
