# Contributing to khanelinix

Thank you for your interest in contributing to khanelinix! This document
provides guidelines for contributing to this Nix-based dotfiles configuration.

## Code Style and Conventions

### Nix Code Style

1. **Library Usage**:
   - Single-line `with lib;` and general `with pkgs;` usage are acceptable
     patterns that do not break static analysis. Avoid block-level `with lib;`
     that obscures variable origin.
   - Prefer inlining `lib.` usages to `inherit (lib)` when 1 or 2 usages of the
     library function
   - Keep `let in` blocks scoped as close to usage as possible

2. **Imports**: Group related imports together within the inputs or let binding

3. **Naming**:
   - Use camelCase for variables
   - Use kebab-case for files/directories

4. **Options**: Define namespace-scoped options (khanelinix.*)
   - Reduce option repetition by using a shared top level option
   - Use top level option values throughout configuration when possible

5. **Conditionals**: Prefer `lib.mkIf`, `lib.optionals`, `lib.optionalString`
   instead of `if then else` expressions
   - Only use `if then else` when it makes the expression too complicated using
     other means

6. **Organization**: Group related items within each module

7. **Theming**: Handle theme toggling with conditional paths and mkIf
   expressions
   - Prefer specific theme module customizations over stylix
   - Prefer all theme modules over the defaults of each module

8. **Reduce Repetition**: Utilize Nix functions and abstractions to minimize
   duplicated code

9. **Patch and Package Routing**:
   - Route by what changes:

     | Need                                                                        | Use         | Notes                                                                                                                     |
     | --------------------------------------------------------------------------- | ----------- | ------------------------------------------------------------------------------------------------------------------------- |
     | Patch a flake input tree (`nixpkgs`, `home-manager`, `nix-darwin`, etc.)    | `patches/`  | Input patches apply before system builders evaluate inputs. See `patches/README.md`.                                      |
     | Patch, pin, override, or change build flags for an existing nixpkgs package | `overlays/` | Use `overrideAttrs` / `overridePythonAttrs`; extend the derivation's `patches` attr there when source patches are needed. |
     | Add software not already in nixpkgs, or a complex local build               | `packages/` | Do not create patched copies of existing nixpkgs packages here.                                                           |

   - The name `patches` is overloaded: root `patches/` is for input trees;
     derivation `patches = ...` is a package build attribute, usually set inside
     an overlay.
   - Prefer `fetchpatch2` for upstream commits and pull requests when a fixed
     patch URL is available.
   - For `fetchpatch2`, start with `hash = lib.fakeHash;`, build once, and copy
     the `got:` SRI hash from the fixed-output derivation failure into the
     derivation.
   - Do **not** use `nix-prefetch-url` as the final hash source for
     `fetchpatch2`. `nix-prefetch-url` hashes the raw downloaded bytes, while
     `fetchpatch2` normalizes the patch before hashing its output.
   - `nix-prefetch-url` is still appropriate for plain `fetchurl` and similar
     raw-download fetchers.
   - Prefer `substituteInPlace` over ad-hoc `sed`/`perl` for local source edits
     inside derivations.
   - Prefer `--replace-fail` so builds fail loudly when upstream source changes,
     signaling that the patch should be reviewed or removed.

10. **External Code and Licensing**:

- Any code, configuration, documentation, script, asset, or other file copied
  from an external/public repository must respect the upstream license.
- Include the upstream license file in-tree alongside the copied content
  (typically `LICENSE`, `LICENSE.txt`, `COPYING`, `NOTICE`, etc.), unless the
  original license is explicitly incompatible with this repository's usage.
- If the upstream project requires attribution or additional notices, include
  those notices as provided by the source alongside the copied files.
- Do not move or rename the original licensing files unless there is a clear
  compatibility reason, and keep their contents unchanged.

### Module Organization

- **Host-specific customization**: Place host facts and host-only overrides in
  host named configuration modules.
- **Platform-specific customization**: Place reusable platform behavior in
  `modules/nixos` or `modules/darwin`.
- **Home application-specific customization**: Place user-space programs,
  dotfiles, and user-session services in `modules/home` wherever possible.
- **User-specific customization**: Place per-user settings in user home
  configurations.
- **Prefer handling customization in home configuration** wherever possible.

#### Platform Module Taxonomy

Use the same taxonomy for reusable platform modules under both `modules/nixos`
and `modules/darwin`:

- **`modules/{nixos,darwin}/services/*`**: wrappers for one concrete daemon,
  subsystem, or platform facility. Examples include `samba`, `cloudflared`,
  `openssh`, `tailscale`, `nfs`, `launchd`, or `nix-daemon`.
- **`modules/{nixos,darwin}/suites/*`**: curated sets of capabilities that
  compose services and low-level system settings. For example, `nas` belongs
  here on NixOS because it composes Samba shares, NFS exports, FUSE
  prerequisites, mount directories, and firewall ports.
- **`modules/{nixos,darwin}/archetypes/*`**: full machine identities or roles.
  For example, `home-lab` belongs here and should enable suites such as `nas`,
  `media-server`, or `observability` rather than acting like a single service.
- **`modules/home/services/*`**: Home Manager-owned user-session services. For
  example, rclone mounts belong here when the mounts should run as a user.

Keep option paths aligned with the directory taxonomy:

```nix
khanelinix.services.<name>.enable = true;
khanelinix.suites.<name>.enable = true;
khanelinix.archetypes.<name>.enable = true;
```

Do not put broad roles such as `home-lab` or capability bundles such as `nas`
under `khanelinix.services.*`.

## Commit Message Convention

This repository follows a **Conventional Commits style** format with a short
subject and a body explaining the reason for the change:

```
type(scope): description

[blank line]
[why this change was needed]
[important context, constraints, or tradeoffs]
```

### Examples:

- `feat(codex): add mcp integration`
- `fix(waybar): restore accidentally deleted icon`
- `refactor(nix): tweak gc schedule`
- `docs(ai-tools): add fixup/autosquash workflow to git skill`
- `chore(flake): lock update`
- `codeburn: 0.9.27 -> 0.9.28` (nixpkgs-style package bump)

### Guidelines:

- Package version bumps may use nixpkgs style (`<package>: <old> -> <new>`) with
  optional `Diff:` and `Changelog:` URLs; those subjects and link lines are
  exempt from the 50- and 72-character limits
- Use lowercase for the description
- Keep the subject line at 50 characters or fewer
- Use imperative mood ("add", "fix", "update", not "added", "fixed", "updated")
- No trailing period in the subject line
- Keep `type` to standard values (`feat`, `fix`, `refactor`, `docs`, `chore`)
- Keep `scope` specific to the primary area affected
- Breaking changes may use `!` (for example: `refactor(devShells)!: ...`)
- Always include a commit body. It can be short, but it must explain why the
  change exists so history stays useful as documentation
- Subject is the what; body is the why, plus any important implementation
  context or constraints
- Keep each body line at 72 characters or fewer and use no more than six
  non-empty body lines
- Git trailers are metadata. Recognized trailing fields do not count toward body
  prose limits
- The commit-message hook also rejects configured output-style markers
- Avoid one-line commits
- Write the body as short prose, not a changelog dump

## Development Workflow

### Before Making Changes

1. **Format code**: Run `nix fmt` (uses treefmt with nixfmt, deadnix, statix)
2. **Run pre-commit hooks**: `nix develop --command pre-commit run --all-files`
3. **Check a specific system**:
   `nix build .#nixosConfigurations.${host}.config.system.build.toplevel`

### Making Changes

1. Follow the code style guidelines above
2. Test your changes on your system
3. Ensure all formatting and checks pass
4. Use secrets management with sops-nix for any sensitive data

### Submitting Changes

1. Create atomic commits. Each commit should represent one independently
   buildable logical unit, not the entire user request.
2. Before committing a multi-file or multi-purpose change, inspect the diff and
   state the commit split plan. Commit setup, enablement, migration, cleanup,
   generated files, formatting, tests, and documentation separately when each
   can stand alone.
3. Prefer one module per commit when changes are logically independent. For
   example, adding a reusable module, enabling that module on hosts, and
   replacing a client package are separate commits when each evaluates on its
   own.
4. If a split would leave an intermediate commit broken or misleading, explain
   why the changes must stay together before committing. Ask before bundling
   unrelated or only loosely related changes.
5. Follow the commit message convention, including a body that explains why.
6. Ensure pre-commit hooks pass.
7. Test that the configuration builds successfully.

## Security

- Never commit secrets or keys to the repository
- Use sops-nix for secrets management
- Follow security best practices in configurations

Thank you for contributing to khanelinix!
