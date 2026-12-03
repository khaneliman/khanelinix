# Archetypes

Archetypes map high-level system profiles to suites.

## NixOS Archetypes

| Archetype   | Common | Desktop | Development | Games | VM  | Wlroots | Special Services       |
| ----------- | ------ | ------- | ----------- | ----- | --- | ------- | ---------------------- |
| workstation | Yes    | Yes     | Yes         | No    | No  | No      | -                      |
| personal    | Yes    | No      | No          | No    | No  | No      | tailscale              |
| gaming      | Yes    | Yes     | No          | Yes   | No  | No      | -                      |
| server      | Yes    | No      | No          | No    | No  | No      | -                      |
| home-lab    | No     | No      | No          | No    | No  | No      | Home Assistant, Podman |
| vm          | Yes    | Yes     | Yes         | No    | Yes | No      | -                      |
| wsl         | No     | No      | No          | No    | No  | No      | Custom WSL config      |

The `home-lab` archetype enables the
[home lab suites](suites.md#home-lab-suites) by default.

## Darwin Archetypes

| Archetype   | Business | Common | Desktop | Development | Networking | Art | Music | Photo | Social | Video | VM  |
| ----------- | -------- | ------ | ------- | ----------- | ---------- | --- | ----- | ----- | ------ | ----- | --- |
| workstation | Yes      | Yes    | Yes     | Yes         | No         | No  | No    | No    | No     | No    | No  |
| personal    | No       | Yes    | No      | No          | No         | Yes | Yes   | Yes   | Yes    | Yes   | No  |
| build-host  | No       | Yes    | No      | No          | Yes        | No  | No    | No    | No     | No    | No  |
| vm          | No       | Yes    | Yes     | Yes         | No         | No  | No    | No    | No     | No    | Yes |

## Usage Patterns

| Archetype       | Purpose                                    | Best For                      |
| --------------- | ------------------------------------------ | ----------------------------- |
| **Workstation** | Full development + desktop                 | Professional development work |
| **Personal**    | Basic system (NixOS) / multimedia (Darwin) | Home use, media consumption   |
| **Gaming**      | Desktop + gaming optimization              | Gaming systems                |
| **Server**      | Minimal system only                        | Headless servers              |
| **Home Lab**    | Storage, media and self-hosted services    | Home servers                  |
| **Build Host**  | Headless macOS builder without Homebrew    | Dedicated Darwin builders     |
| **VM**          | Desktop + development + VM services        | Virtual machine guests        |
| **WSL**         | Windows subsystem optimization             | Windows development           |
