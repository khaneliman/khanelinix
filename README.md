<h3 align="center">
 <img src="https://avatars.githubusercontent.com/u/1778670?v=4" width="100" alt="Logo"/><br/>
 <img src="https://raw.githubusercontent.com/catppuccin/catppuccin/main/assets/misc/transparent.png" height="30" width="0px"/>
 <img src="https://nixos.org/logo/nixos-logo-only-hires.png" height="20" /> NixOS Config for <a href="https://github.com/khaneliman">Khaneliman</a>
 <img src="https://raw.githubusercontent.com/catppuccin/catppuccin/main/assets/misc/transparent.png" height="30" width="0px"/>
</h3>

<p align="center">
 <a href="https://github.com/khaneliman/khanelinix/stargazers"><img src="https://img.shields.io/github/stars/khaneliman/khanelinix?colorA=363a4f&colorB=b7bdf8&style=for-the-badge"></a>
 <a href="https://github.com/khaneliman/khanelinix/commits"><img src="https://img.shields.io/github/last-commit/khaneliman/khanelinix?colorA=363a4f&colorB=f5a97f&style=for-the-badge"></a>
  <a href="https://wiki.nixos.org/wiki/Flakes" target="_blank">
 <img alt="Nix Flakes Ready" src="https://img.shields.io/static/v1?logo=nixos&logoColor=d8dee9&label=Nix%20Flakes&labelColor=5e81ac&message=Ready&color=d8dee9&style=for-the-badge">
</a>
</p>

Welcome to khanelinix, a modular NixOS, nix-darwin, and Home Manager
configuration repository. It unifies Linux workstations and servers with macOS
around TokyoNight theming (Stylix plus curated per-app palettes),
[khanelivim](https://github.com/khaneliman/khanelivim), shared keyboard-first
ergonomics across compositors and macOS window managers, Ghostty,
`limux`/`cmux`, and `tmux`/`sesh`/`zellij` multiplexers, and declarative AI
tooling under `modules/common/ai-tools/`.

## Table of Contents

1. [Getting Started](#getting-started)
2. [Features](#features)
3. [Customization](#customization)
4. [Exported Packages](#exported-packages)
5. [Screenshots](#screenshots)
6. [Resources](#resources)

![Overview](assets/overview.png)

## Getting Started

Before diving in, ensure that you have Nix installed on your system. If not, you
can download and install it from the official
[Nix website](https://nixos.org/download.html) or from the
[Determinate Systems installer](https://github.com/DeterminateSystems/nix-installer).
On macOS, Nix is sufficient to build the neutral examples. Follow the
[nix-darwin instructions](https://github.com/nix-darwin/nix-darwin) before the
first activation of your adapted configuration.

### Clone this repository to your local machine

```bash
# New machine without git
nix-shell -p git

# Clone
git clone https://github.com/khaneliman/khanelinix.git
cd khanelinix

# Choose and adapt a neutral first-host/first-home configuration.
# See docs/start-here.md before building or activating a new machine.
nix build .#docs-html
```

Read [Start Here](docs/start-here.md) for tested public consumer examples and
[support boundaries](docs/support.md) for verification levels. Existing fleet
outputs are not generic installation profiles.

### Remote deploy

```bash
# List available hosts
nix run .#deploy

# Deploy to remote host
nix run .#deploy -- <host> [switch|boot|test|build]

# Shell aliases, one per remote host, generated from the host inventory
deploy-bruddynix
deploy-khanelimac
```

The app resolves the flake from `NH_FLAKE`, so the aliases work from any
directory.

## Features

Here's an overview of what my Nix configuration offers:

- **Unified Multi-Host Stack**:
  - [Khanelivim](https://github.com/khaneliman/khanelivim) Neovim configuration
    built with nixvim and matched to host profiles and active TokyoNight colors.
  - Shared Wayland compositors (`hyprland`, `niri`, `sway`) and macOS window
    management (`yabai`, `skhd`, `aerospace`, `hammerspoon`) with aligned `1..8`
    workspaces, `limux`/`cmux` workspace terminals, Ghostty, and
    `tmux`/`sesh`/`zellij`.
  - Reusable NixOS, `nix-darwin`, and Home Manager modules exported cleanly via
    `nixosModules.default`, `darwinModules.default`,
    `homeManagerModules.default`, `overlays`, and `packages`.

- **macOS Support**: Manage macOS declaratively with
  [nix-darwin](https://github.com/nix-darwin/nix-darwin), Stylix, and Homebrew
  integration for GUI applications.

- **Home Manager**: Manage dotfiles, user services, themes, and desktop
  environments with
  [Home Manager](https://github.com/nix-community/home-manager).

- **DevShell Support**: The flake provides language and repository `devShells`
  in `flake/dev/shells/` for maintaining the repository and project toolchains.

- **CI and Caching**: GitHub Actions in `.github/workflows/check.yml` validates
  flake templates, runs `nix flake check` (including `docs-html`,
  `neutral-consumers`, and `standalone-homes`) and pre-commit hooks on Linux,
  evaluates `aarch64-darwin` derivations, and uses the `khanelinix`
  [Cachix](https://github.com/cachix/cachix) binary cache.

- **Utilize sops-nix**: Secret management with
  [sops-nix](https://github.com/Mic92/sops-nix) for secure and encrypted
  handling of sensitive information.

## Customization

My Nix configuration is built using
[flake-parts](https://github.com/hercules-ci/flake-parts), providing a flexible
and modular approach to managing your Nix environment. Here's how it works:

- **Flake Parts Structure**: The configuration uses flake-parts to organize
  outputs into modular parts, with the main flake definition importing from the
  `flake/` directory for better organization.

- **Custom Library**: The `lib/` directory contains custom library functions and
  utilities that extend the standard nixpkgs lib, providing additional helpers
  for system configuration.

- **Package Management**: The `packages/` directory contains custom packages
  exported by the flake. Each package is built using `callPackage` and can be
  used across different system configurations.

- **Modular Configurations**: The `modules/` directory defines reusable NixOS,
  Darwin, and Home Manager modules. This modular approach allows for consistent
  configuration across different platforms and systems.

- **Overlay System**: Custom overlays in the `overlays/` directory modify and
  extend the nixpkgs package set, allowing for package customizations and
  additions.

- **System Configurations**: Host-specific configurations are organized in
  `systems/` with separate directories for different architectures
  (`x86_64-linux`, `aarch64-darwin`).

- **Home Configurations**: User-specific Home Manager configurations in the
  `homes/` directory, organized by user and system architecture.

- **Development Environment**: A partitioned development environment in
  `flake/dev/` provides development shells, formatting tools, and checks
  separate from the main flake outputs.

This flake-parts based approach provides excellent modularity and makes it easy
to maintain and extend the configuration while keeping related functionality
organized.

## Exported Modules and Packages

Run exported packages directly with:

```console
nix run --extra-experimental-features 'nix-command flakes' github:khaneliman/khanelinix#<packageName>
```

Or consume `nixosModules.default`, `darwinModules.default`,
`homeManagerModules.default`, `overlays`, and `packages` from your own flake
(see [Start Here](docs/start-here.md)):

```nix
{
  inputs.khanelinix = {
    url = "github:khaneliman/khanelinix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, khanelinix, ... }:
    {
      nixosConfigurations.my-host = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          khanelinix.nixosModules.default
          {
            nixpkgs.overlays = [ khanelinix.overlays.default ];
          }
        ];
      };
    };
}
```

## Screenshots

### macOS

<!-- screenshots:macos:start -->

![macOS desktop with SketchyBar, Neovim, Yazi, and Fastfetch](assets/screenshots/macos-desktop.webp)

<table>
  <tr>
    <td align="center"><img alt="macOS desktop with SketchyBar GitHub notifications popup open" src="assets/screenshots/macos-bar.webp" /><br/><sub>GitHub Notifications</sub></td>
    <td align="center"><img alt="macOS desktop with Dynamic Island SketchyBar notification" src="assets/screenshots/macos-island.webp" /><br/><sub>Dynamic Island</sub></td>
  </tr>
</table>
<!-- screenshots:macos:end -->

### NixOS

<!-- screenshots:nixos:start -->

![NixOS Hyprland desktop with Waybar, Neovim, Yazi, and Fastfetch](assets/screenshots/nixos-desktop.webp)

<table>
  <tr>
    <td align="center"><img alt="NixOS SwayNC control center and Waybar" src="assets/screenshots/nixos-control-center.webp" /><br/><sub>SwayNC Control Center</sub></td>
    <td align="center"><img alt="NixOS desktop with Vicinae launcher" src="assets/screenshots/nixos-launcher.webp" /><br/><sub>Vicinae Launcher</sub></td>
  </tr>
</table>
<!-- screenshots:nixos:end -->

## Resources

Other configurations from where I learned and copied:

- [JakeHamilton/config](https://github.com/jakehamilton/config) (main
  inspiration and initial structure)
- [FelixKratz/dotfiles](https://github.com/FelixKratz/dotfiles) (Sketchybar
  design and implementation)
- [Fufexan/dotfiles](https://github.com/fufexan/dotfiles)
- [NotAShelf/nyx](https://github.com/NotAShelf/nyx)
