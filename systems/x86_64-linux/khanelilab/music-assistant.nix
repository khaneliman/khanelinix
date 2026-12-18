{ config, lib, ... }:
let
  mediaServer = config.khanelinix.suites.media-server;
  cacheAppdata = mediaServer.cacheAppdataDir;
  media = mediaServer.mediaDir;
  containers = config.virtualisation.oci-containers.containers;
in
{
  config = lib.mkMerge [
    (lib.mkIf mediaServer.enable {
      # Official Music Assistant OCI image keeps bundled commercial provider
      # credentials (such as Apple Music MusicKit) that nixpkgs strips for
      # redistribution licensing, while preserving /mnt/pool/appdata state.
      virtualisation.oci-containers.containers = {
        music-assistant = {
          image = "ghcr.io/music-assistant/server:latest";
          autoStart = true;
          volumes = [
            "${cacheAppdata}/music-assistant:/data"
            "${media}/music:/media/music:ro"
          ];
          environment = {
            TZ = "America/Chicago";
            LOG_LEVEL = "info";
          };
          # Host networking is required for mDNS/AirPlay/Chromecast/DLNA/Sendspin
          # speaker discovery and loopback access to bgutil-pot-provider.
          extraOptions = [
            "--network=host"
            "--pids-limit=2048"
            ''--health-cmd=python3 -c 'import urllib.request; urllib.request.urlopen("http://127.0.0.1:8095/", timeout=5)' >/dev/null || exit 1''
            "--health-interval=30s"
            "--health-timeout=10s"
            "--health-retries=6"
            "--health-start-period=60s"
          ];
        };

        # Required by Music Assistant's YouTube Music provider (default
        # http://127.0.0.1:4416/ping); kept loopback-only on the host.
        bgutil-pot-provider = {
          image = "brainicism/bgutil-ytdlp-pot-provider:latest";
          autoStart = true;
          networks = [ "khaneproxy" ];
          ports = [ "127.0.0.1:4416:4416" ];
          environment.TZ = "America/Chicago";
          extraOptions = [
            "--init"
            "--pids-limit=512"
            "--health-cmd=node -e 'fetch(\"http://127.0.0.1:4416/ping\").then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))'"
            "--health-interval=30s"
            "--health-timeout=10s"
            "--health-retries=6"
            "--health-start-period=30s"
          ];
        };
      };

      # Start the YouTube Music PO Token provider before Music Assistant when
      # enabled, without making Music Assistant fail if the sidecar restarts.
      systemd.services.${containers.music-assistant.serviceName} =
        lib.mkIf (containers.bgutil-pot-provider.autoStart or false)
          {
            wants = [ "${containers.bgutil-pot-provider.serviceName}.service" ];
            after = [ "${containers.bgutil-pot-provider.serviceName}.service" ];
          };

      # networking.nix already accepts 192.168.1.0/24 on br0 and tailscale0 is
      # trusted, so 8095 (web UI/API) stays reachable from the LAN and Tailscale
      # without exposing it to routed IoT VLAN speakers. Only the audio stream
      # server (8097) and Sendspin (8927) need global ingress for VLAN 20 players.
      networking.firewall.allowedTCPPorts =
        lib.optionals (containers.music-assistant.autoStart or false)
          [
            8097
            8927
          ];
    })

    # Dormant native Home Assistant Core wiring: HA currently runs inside the
    # HAOS KVM VM on khanelilab, but keeping this package linked here preserves
    # parity if native Home Assistant Core is ever enabled.
    (lib.mkIf config.khanelinix.services.home-assistant.enable {
      services.home-assistant = {
        extraComponents = [ "music_assistant" ];
        config.homeassistant.packages.music_assistant_quiet_hours = "!include ${./home-assistant/packages/music-assistant-quiet-hours.yaml}";
      };
    })
  ];
}
