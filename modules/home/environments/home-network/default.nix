{
  config,
  lib,
  pkgs,
  osConfig ? { },
  ...
}:
let
  inherit (lib) mkIf;
  inherit (lib) types;
  inherit (lib.khanelinix) mkOpt;

  cfg = config.khanelinix.environments.home-network;

  # Get server hostnames from OS config if available, otherwise use local setting
  serverHostname =
    let
      hostname = osConfig.khanelinix.environments.home-network.serverHostname or "";
    in
    if hostname != "" then hostname else cfg.serverHostname;
  serverLocalHostname =
    let
      hostname = osConfig.khanelinix.environments.home-network.serverLocalHostname or "";
    in
    if hostname != "" then hostname else cfg.serverLocalHostname;

  # The Tailscale (MagicDNS) aliases are only emitted when the daemon/app is
  # enabled. Basic aliases resolve over mDNS (.local) to avoid Tailscale SSH
  # re-auth on local connections.
  tailscaleEnabled = osConfig.khanelinix.services.tailscale.enable or false;

  baseServer = {
    IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
    IdentitiesOnly = true;
    User = config.khanelinix.user.name;
  };

  # Unraid root inventory access. Persist the key in
  # /boot/config/ssh/root.pubkeys, then copy it to /root/.ssh/authorized_keys
  # and restart sshd when active root key auth needs to be refreshed.
  rootServer = {
    BatchMode = true;
    IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
    IdentitiesOnly = true;
    KbdInteractiveAuthentication = false;
    PasswordAuthentication = false;
    PreferredAuthentications = "publickey";
    User = "root";
  };

  # Hermes is a Docker container on the home server, so its repair steps need
  # root there and travel as one script over the SSH session.
  hermesReauth = pkgs.writeShellApplication {
    name = "hermes-reauth";
    text = ''
      provider=''${1:-codex}
      case "$provider" in
        codex | google) ;;
        *)
          echo "usage: hermes-reauth [codex|google]" >&2
          exit 2
          ;;
      esac
      exec ssh -tt austinserver-root-ts "provider=$provider; $(< ${./hermes-reauth.sh})"
    '';
  };
in
{
  options.khanelinix.environments.home-network = with types; {
    enable = lib.mkEnableOption "home network environment";
    serverHostname = mkOpt str "" "Home server MagicDNS hostname";
    serverLocalHostname = mkOpt str "" "Home server LAN (mDNS) hostname";
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = serverHostname != "" && serverLocalHostname != "";
        message = "Home network requires explicit serverHostname and serverLocalHostname.";
      }
    ];
    # MPD music directory for home network. Kept on the MagicDNS name so it
    # mounts both on-LAN and remotely; NFS is not subject to Tailscale SSH.
    khanelinix.services.mpd.musicDirectory = mkIf config.khanelinix.services.mpd.enable (
      lib.mkDefault "nfs://${serverHostname}/mnt/user/data/media/music"
    );

    home.packages = mkIf tailscaleEnabled [ hermesReauth ];

    # Run once from each client host that needs access:
    # ssh-copy-id -i ~/.ssh/id_ed25519.pub ${config.khanelinix.user.name}@${serverLocalHostname}
    programs.ssh.enable = lib.mkDefault true;
    programs.ssh.settings = lib.mkMerge [
      {
        "austinserver austinserver.local server" = lib.mkDefault (
          baseServer // { HostName = serverLocalHostname; }
        );
        "austinserver-root" = lib.mkDefault (rootServer // { HostName = serverLocalHostname; });
      }
      (mkIf tailscaleEnabled {
        "austinserver-ts" = lib.mkDefault (baseServer // { HostName = serverHostname; });
        "austinserver-root-ts" = lib.mkDefault (rootServer // { HostName = serverHostname; });
      })
    ];
  };
}
