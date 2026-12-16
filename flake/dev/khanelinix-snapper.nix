{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "khanelinix-snapper";
  requiredFeatures.kvm = false;
  nodes.machine =
    { lib, ... }:
    {
      imports = [
        ../../modules/nixos/services/snapper
        ../../systems/x86_64-linux/khanelinix/snapper.nix
        { options.khanelinix.user.name = lib.mkOption { default = "demo"; }; }
      ];
      users.users.demo.isNormalUser = true;
      networking.useDHCP = false;
      virtualisation = {
        vlans = [ ];
        qemu.networkingOptions = lib.mkForce [ "-nic none" ];
        emptyDiskImages =
          map
            (serial: {
              size = 1024;
              driveConfig.deviceExtraOpts = { inherit serial; };
            })
            [
              "system"
              "data"
            ];
        fileSystems = {
          "/home" = {
            device = "/dev/disk/by-id/virtio-system";
            fsType = "btrfs";
            autoFormat = true;
          };
          "/data" = {
            device = "/dev/disk/by-id/virtio-data";
            fsType = "btrfs";
            autoFormat = true;
          };
        }
        // lib.genAttrs [ "/home/demo/Documents" "/home/demo/Pictures" ] (mount: {
          device = "/dev/disk/by-id/virtio-data";
          fsType = "btrfs";
          options = [
            "noauto"
            "subvol=@userdata/@${lib.toLower (baseNameOf mount)}"
          ];
        });
      };
    };
  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.succeed("systemctl stop snapper-timeline.timer snapper-cleanup.timer")
    machine.fail("systemctl cat snapper-boot.service")
    home = "/home/demo"
    docs = f"{home}/Documents"
    pics = f"{home}/Pictures"
    machine.succeed(f"mkdir -p /data/@userdata {docs} {pics}",
                    "btrfs subvolume create /data/@userdata/@documents /data/@userdata/@pictures",
                    "systemctl start home-demo-Documents.mount home-demo-Pictures.mount",
                    f"chown demo:users {docs} {pics}")
    # A hidden data mount must not authorize writes to a covering system mount.
    wrong = "/home/@userdata/@documents"
    machine.succeed("mkdir /home/@userdata", f"btrfs subvolume create {wrong}",
                    f"mount --bind {wrong} {docs}")
    machine.fail("systemctl start snapperd.service")
    machine.succeed(f"test ! -e {wrong}/.snapshots", f"umount {docs}")

    # Check a wrong device and a wrong subvolume independently.
    machine.succeed("systemctl stop home-demo-Documents.mount")
    for source in (wrong, pics):
        machine.succeed(f"mount --bind {source} {docs}")
        machine.fail("systemctl start snapperd.service")
        machine.succeed(f"test ! -e {source}/.snapshots", f"umount {docs}")
    machine.succeed("systemctl start home-demo-Documents.mount",
                    "systemctl reset-failed snapperd.service")

    machine.succeed(f"mkdir {docs}/.snapshots", f"touch {docs}/.snapshots/keep")
    machine.fail("systemctl start snapperd.service")
    machine.succeed(f"mv {docs}/.snapshots {docs}/existing", f"ln -s existing {docs}/.snapshots")
    machine.fail("systemctl start snapperd.service")
    machine.succeed(f"test -f {docs}/existing/keep", f"unlink {docs}/.snapshots",
                    "systemctl reset-failed snapperd.service")

    for path in (docs, pics):
        machine.succeed(f"echo {path} > {path}/example")
    machine.succeed("systemctl --wait start snapper-timeline.service",
                    "systemctl restart snapperd.service")
    for path in (docs, pics):
        machine.succeed(f"rm {path}/example",
                        f"test $(stat -c '%u:%a' {path}/.snapshots) = 0:700",
                        f"grep -Fx {path} {path}/.snapshots/1/snapshot/example")

    # Age ten hourly snapshots so cleanup can prune without waiting a real day.
    machine.succeed("systemctl stop snapperd.service",
                    "for i in $(seq 2 10); do snapper --no-dbus -c documents create -c timeline; done",
                    f"""for i in $(seq 1 10); do
                        stamp=$(printf '2001-03-01 %02d:00:00' "$i")
                        sed -i "s|<date>.*</date>|<date>$stamp</date>|" {docs}/.snapshots/$i/info.xml
                    done""")

    def retained() -> int:
        machine.succeed("systemctl --wait start snapper-cleanup.service")
        return int(machine.succeed(f"ls -d {docs}/.snapshots/[0-9]* | wc -l"))

    normal = retained()
    machine.succeed(f"fallocate -l $(( $(stat -f -c '%a*%S' {docs}) - 104857600 )) {docs}/pressure")
    assert 2 <= retained() < normal <= 7

    machine.succeed("systemctl stop snapperd.service home-demo-Documents.mount",
                    "systemctl mask --runtime home-demo-Documents.mount",
                    "systemctl daemon-reload")
    machine.fail("systemctl start snapperd.service",
                 "systemctl --wait start snapper-timeline.service",
                 "systemctl --wait start snapper-cleanup.service")
    machine.succeed(f"test ! -e {docs}/.snapshots")
  '';
}
