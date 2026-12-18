# AustinServer migration

This host prepares a native-first replacement for AustinServer, inventoried on
2026-09-19. It is not an installation script. Nothing in this change deploys the
host, copies application state, formats disks, or starts the source workloads.

The selected storage target is mergerfs with SnapRAID for HDD media. Independent
protection for SSD application state and VM disks remains a cutover
prerequisite. Do not treat the single-device Btrfs pools or their local
snapshots as backups.

## Workload contract

The 35 running source containers map to 11 native services and 24 OCI
containers. HomeAssistant and FreeIPA remain VMs. Definitions for other
historical workloads remain available, but are not automatically started by this
host.

| Source workload                            | Target                                                                 |
| ------------------------------------------ | ---------------------------------------------------------------------- |
| Plex, Jellyfin                             | Native services, existing state and GPU access                         |
| Lidarr, Radarr, Sonarr, Prowlarr, Tautulli | Native services, retained application paths                            |
| HermesAgent                                | Native gateway with flat existing state and no Docker control path     |
| Redis                                      | Native Valkey, loopback and the private application bridge             |
| Unraid-Cloudflared-Tunnel                  | Native token-managed tunnel; routes remain remotely managed            |
| GitHub-Triage                              | Native nginx serving the existing Hermes reports                       |
| Remaining 24 containers                    | Docker, pinned to the source running image digests in `images.nix`     |
| Music Assistant, bgutil-pot-provider       | Docker (`music-assistant.nix`), pinned in `images.nix` (added 2026-12) |
| Syncthing                                  | Home Manager user service, same SOPS identity (added 2026-12)          |
| HomeAssistant                              | Existing HAOS VM, including Supervisor; not native Home Assistant Core |
| FreeIPA                                    | Existing identity/DNS/CA VM                                            |

`workloads.nix` selects active services. `containers.nix` preserves Docker
networks, aliases and publications. `music-assistant.nix` adds the standalone
Music Assistant server (host networking, official image for bundled commercial
provider credentials) and its loopback-only `bgutil-pot-provider` sidecar.
`media.nix` preserves UID 99/GID 100 and service-local `/config`, `/data`,
`/media` and `/plexlogs` paths where required. Native package versions can
differ from the source containers. A successful Nix build does not prove that an
application can upgrade its existing database.

## Checking and updating image pins

Run the updater from inside this checkout. Select one container from
`images.nix`. A pin without a tag requires an explicit `--tag`; the tool never
assumes `latest`. A pin that already includes a tag uses that same tag.

```sh
nix run .#update-container-digests -- --check ah-webapp-dev --tag main
nix run .#update-container-digests -- --update ah-webapp-dev --tag main
git diff -- systems/x86_64-linux/khanelilab/images.nix
```

The check reports whether the registry's tag still points to the pinned digest:
exit 0 means it matches, 1 means it differs, and 2 means the check failed. The
updater verifies that the tag resolves to a Linux amd64 image and uses the
registry's top-level manifest digest. If the existing pin points to a
platform-specific manifest, that digest may differ from the top-level digest
even when the Linux amd64 image is unchanged.

`--update` changes only the selected digest in the working tree. It does not
stage, commit, pull image layers, or deploy. Review the upstream changes and the
resulting diff before using a new pin.

## Storage prerequisites

- Provision a separate OS disk with the layout expected by `hardware.nix`: Btrfs
  label `nixos`, subvolume `/@`, and a FAT EFI partition labelled `EFI`. The
  disabled `disks.nix` is an obsolete template, not a migration procedure.
- Verify the four data-disk UUIDs and both SSD UUIDs against `storage.nix`. They
  identify the existing filesystems and must not be reformatted.
- Provision a separate XFS filesystem labelled `snapraid-parity` for
  `/mnt/parity/snapraid.parity`. Size it for the largest protected data disk,
  including filesystem overhead. It is not a mergerfs branch.
- Reusing the existing Unraid parity disk requires a separate, deliberate
  provisioning step. Its current contents cannot be converted into SnapRAID
  parity. Repurposing it removes the old parity-based rollback path.
- Establish independent backups for `/mnt/pool/appdata`, the VM disks under
  `/mnt/cache/domains`, and other irreplaceable SSD data. Test restoration
  before cutover. No backup destination or SSD mirror is configured here.
- Audit media placement before the initial sync. mergerfs does not implement
  Unraid's Mover. Its existing-path allocation policy can place new files on an
  SSD if the parent directory exists there. Media on either SSD is outside the
  SnapRAID data set. Settle HDD placement or a deliberate transfer policy first.

The data disks are configured writable for the selected target. Merely mounting
those disks writable can replay filesystem journals and invalidate Unraid
parity. Do not boot this configuration against the live array for a read-only
rehearsal. Use isolated copies, or an explicitly read-only rehearsal
configuration instead.

SnapRAID sync runs at 03:00. Scrub runs Sunday at 04:00, covering 8% of blocks
older than 10 days. Both jobs require all data, SSD-content and parity mounts.
The combined `/mnt/user` mount also requires the parity mount.

Parity covers the last successful sync, not every write. Routine deletions are
accepted by the next sync. Stock empty-disk and UUID checks remain enabled;
there is no custom partial-deletion threshold. Appdata, VM and system
directories are excluded. SnapRAID is not a substitute for independent backups.

## Backup and restore

`khanelinix.services.restic` is available but not enabled on this host. Once an
independent destination and credentials are provisioned, set
`khanelinix.services.restic.enable = true` and define jobs under
`khanelinix.services.restic.backups` using the NixOS `services.restic.backups`
options. Set `repository` or `repositoryFile`, and reference runtime SOPS files
for `passwordFile` and, if needed, the backend's `environmentFile`. Choose the
schedule and retention for the destination. Use `timerConfig = null` for a
manual rehearsal. For jobs that depend on configured mounts for sources,
staging, or a local repository, set
`systemd.services."restic-backups-<job>".unitConfig.RequiresMountsFor` so the
job cannot silently read from or write to the underlying directories.

Inventory both appdata paths and back up the underlying data once, plus the VM
state and other irreplaceable SSD data. Do not point a scheduled job at raw live
SQLite databases or running guest disks:

- For SQLite, stop the writers before copying, or use the application's
  supported export or SQLite's `.backup` to stage a consistent copy. Do not copy
  a live database and its WAL as separate files; they can change between reads.
  If state spans multiple databases or other files, use an application-level
  export or stop all writers to capture them together.
- For HAOS and FreeIPA, shut down the guests before copying their disk chains
  and NVRAM, or use a supported guest-quiesced backup that exports a stable
  point-in-time copy. A raw copy of an active disk is not a verified guest
  backup.

Back up the completed exports or offline copies, not the corresponding live
paths. If a job uses `backupPrepareCommand` for staging, have it fail the job if
the current export fails, rather than letting restic read a stale copy. Keep
staging stable until restic finishes.

Use `runCheck = true` to check the repository after a backup, or set it in a
separately scheduled job with no backup inputs or pruning options. Use
`checkOpts = [ "--read-data" ]` when the check should read all stored data;
schedule it for the time and bandwidth that requires. A repository check does
not prove recoverability. Before cutover, use the upstream `restic-<job>`
wrapper to list snapshots, run `check --read-data`, and run
`restore <snapshot-id> --verify --target <scratch-directory>`. Check restored
file metadata, open the restored databases, and boot restored guests in an
isolated rehearsal environment. Never restore over the source state as a test.

## State and credentials

Preserve file ownership, permissions, extended attributes and symlinks when
copying state. Shut down stateful applications and guests for the final copy.
Keep an untouched backup before any native service opens an existing database.

| Source                                                   | Destination or treatment                                                             |
| -------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Existing `/mnt/pool/appdata` and `/mnt/user/appdata`     | Retain the existing trees; do not create empty replacement application directories   |
| `/mnt/cache/domains/Hassio/haos-recovered.qcow2`         | Same physical SSD path, used directly by HomeAssistant                               |
| `/mnt/cache/domains/FreeIPA/vdisk1.img`                  | Same physical SSD path, used directly by FreeIPA                                     |
| `/etc/libvirt/qemu/nvram/HomeAssistant_VARS-pure-efi.fd` | `/var/lib/libvirt/qemu/nvram/HomeAssistant_VARS.fd`                                  |
| `/etc/libvirt/qemu/nvram/FreeIPA_VARS-pure-efi.fd`       | `/var/lib/libvirt/qemu/nvram/FreeIPA_VARS.fd`                                        |
| `/boot/config/plugins/compose.manager/projects`          | `/mnt/pool/appdata/compose-projects`                                                 |
| Source host `/etc/ssh/ssh_host_ed25519_key`              | Preserve securely at the same destination path for host identity and SOPS decryption |

The imported NVRAM files must remain byte-for-byte intact and each be 131072
bytes. The VM definitions use compatible legacy-size OVMF firmware. Do not
replace these files with fresh firmware templates. Import the two files, not
Unraid's entire libvirt configuration or autostart directory. Systemd owns the
mount-guarded guest startup. Libvirt may change individual disk/NVRAM ownership
while a guest runs; verify parent-directory traversal on the target.

The copied Compose projects are retained only as migration evidence. They are
not mounted into Hermes or a container-management application. Do not start old
stacks that duplicate workloads now managed by NixOS. A future project-control
broker must use fixed project definitions and explicit owner approval; it must
not restore a generic Docker socket or API path.

`secrets/khanelilab/services.yaml` contains encrypted migration credentials.
System services consume runtime SOPS files, not plaintext Nix-store values.
Samba installs a fresh writable password database from `samba-passwd` before
each smbd start. Rotating that secret restarts smbd; make lasting password
changes in SOPS, since local changes are overwritten on the next start. The
rclone configuration is seeded only when absent so that OAuth refreshes survive
restarts. Refresh the captured credentials before cutover if the source has
changed. The main user's pre-existing Home Manager secrets also require their
personal SSH/age identity or a deliberate rekey; the imported server key does
not replace it.

## Music Assistant and Home Assistant state

`music-assistant.nix` and `images.nix` manage container wiring, image digests,
and firewall ports (`8097` and `8927` TCP for routed IoT VLAN speakers; `8095`
stays restricted to the trusted LAN and Tailscale interfaces) declaratively.
Application customizations split across two boundaries:

- **Music Assistant runtime state** (`/mnt/pool/appdata/music-assistant`): Music
  Assistant atomically rewrites `settings.json` on sync and task runs and stores
  its Fernet encryption key, encrypted provider credentials (Apple Music,
  YouTube Music, Plex, Home Assistant), `server_id`, discovered player IDs, and
  sync groups inside that single file alongside live SQLite databases
  (`library.db`, `auth.db`, `audio_analysis.db` with WAL files) and WebRTC keys.
  Stop `music-assistant` before backing up or copying this directory so SQLite
  WAL files and `settings.json` stay consistent, and preserve the directory
  intact across cutover so Home Assistant's `music_assistant` integration keeps
  matching `server_id` and player IDs. `music-assistant-topology.yaml` tracks a
  secret-free reference export of the five sync groups (`Whole House`,
  `Common Areas`, `Basement`, `Main Floor`, `Upstairs`), Cast Sendspin opt-ins,
  AVR/soundbar volume caps, disabled Apple TV players, the disabled Home
  Assistant player bridge, and `speech_engine` (`tts.piper` via Home Assistant)
  for audit or rebuild.
- **Home Assistant customizations**: Live Home Assistant runs inside the HAOS VM
  (`haos-recovered.qcow2`), so host NixOS does not write `/config` inside the
  guest. `home-assistant/packages/music-assistant-quiet-hours.yaml` exports the
  `Speaker Party Override` helper and `Speaker group quiet hours` (20:00-08:00)
  automation as a standard Home Assistant package. `music-assistant.nix` wires
  it into `services.home-assistant` if `khanelinix.services.home-assistant` is
  ever enabled. To adopt it inside HAOS instead of UI storage, enable
  `homeassistant: { packages: !include_dir_named packages }` in
  `/config/configuration.yaml`, copy the file to `/config/packages/`, and delete
  the UI-created helper and automation before reloading so neither duplicates.

## Network and share checks

- On the same physical server, the target statically takes over the UniFi
  reservation `192.168.1.10/24`, gateway `192.168.1.1`. Stop the source first.
  Only the main LAN (`192.168.1.0/24`) is trusted on `br0`;
  `music-assistant.nix` opens TCP `8097` and `8927` for routed IoT VLAN 20
  speakers while keeping the `8095` web UI/API restricted to the trusted LAN and
  Tailscale interfaces. Test Chromecast and Sendspin playback to VLAN 20
  speakers during cutover rehearsal (with matching UniFi IoT-to-host rules for
  TCP `8097` and `8927`). Tailscale SSH stays enabled without advertising subnet
  or exit routes.
- The wired NIC is matched by permanent MAC and named `lan0`, then attached to
  `bond0`. The bridge `br0` uses that MAC too. Check both against the UniFi
  reservation before takeover and after any hardware change.
- Time Machine uses Docker IPvlan L2 on `br0` with a static `192.168.1.2`. It
  shares the server MAC, so keep it outside the UniFi DHCP pool (`192.168.1.50`
  to `192.168.1.254`) without a second reservation. Check discovery from a Mac.
- Private SMB shares are `appdata`, `data`, `isos`, `dropbox`, `google` and
  `onedrive`. The `google` share points to the actual `googledrive` mount.
- NFS exports the three local shares and four cloud mounts to `100.64.0.0/10`.
  Cloud mounts have distinct filesystem IDs and mountpoint guards. Test client
  remount/reconnect behavior; unchanged source filehandles are not promised.
- Check saved NPM upstream names, authentication redirects and Cloudflare tunnel
  routes. Cloudflare's remotely managed route configuration is not represented
  by a local catch-all ingress rule.

## Rehearsal and cutover

1. Build the target and run repository checks without activating it:

   ```sh
   nix fmt
   nix develop --command pre-commit run --all-files
   nix build --no-link .#checks.x86_64-linux.khanelilab-cutover
   nix build .#nixosConfigurations.khanelilab.config.system.build.toplevel --no-link
   ```

   The VM check uses disposable storage. It does not verify a restore from your
   backups or boot the migrated guest.

2. Rehearse native services against isolated copies of their application state.
   Check database migrations, saved paths, download-client connections, library
   scans, playback and hardware transcoding. Preserve a version-compatible
   rollback copy; Nix generation rollback cannot undo a database migration.
3. Complete OS/parity provisioning and independent SSD backups. Verify source
   shutdown, final state copies, host keys, NVRAM and Compose projects.
4. Keep application writers stopped during the initial parity synchronization.
   Review `snapraid diff`, run the initial sync and check the resulting status.
   Do not resume workloads with an incomplete or failed initial sync.
5. Validate Secure Boot enrollment and retain the generated signing keys.
   Confirm the host boots and all required filesystems mount before enabling
   normal workload operation.
6. Check `systemctl --failed`, `docker ps`, `virsh list --all`, rclone user
   units, SMB/NFS access, HAOS apps, and FreeIPA DNS/Kerberos/LDAP from existing
   clients.
7. Exercise a media download/import/rename/delete cycle and verify its physical
   disk placement. Check the next SnapRAID sync and scrub logs.

No source databases were migrated, VM disks booted, hardware mounts exercised,
or source services restarted while preparing this configuration. Those runtime
checks remain required even when all build-time checks pass.
