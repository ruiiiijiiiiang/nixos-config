{ consts, ... }:
let
  hostName = "vm-public";
  lanInterface = "lan0";
  inherit (consts) addresses;
in
{
  system.stateVersion = "25.11";
  networking.hostName = hostName;

  custom = {
    platforms.vm = {
      disks.enable = true;
      hardware.enable = true;
      networking = {
        enable = true;
        inherit lanInterface;
      };
    };

    roles.headless = {
      networking.enable = true;
      packages.enable = true;
      security.enable = true;
      services.enable = true;
    };

    services = {
      apps = {
        tools.microbin.enable = true;
        web = {
          searxng.enable = true;
          website.enable = true;
        };
        ai.zeroclaw.enable = true;
      };

      infra = {
        podman = {
          enable = true;
          autoUpdate.enable = true;
        };
      };

      networking = {
        cloudflared = {
          enable = true;
          tunnelName = "home";
        };
        nginx.enable = true;
      };

      observability = {
        beszel.agent.enable = true;
        dockhand.agent.enable = true;
        loki.agent.enable = true;
        prometheus.exporters = {
          nginx.enable = true;
          node.enable = true;
          podman.enable = true;
        };
      };

      security = {
        crowdsec = {
          enable = true;
          listenAddress = addresses.localhost;
        };
        fail2ban.enable = true;
        krawl.enable = true;
        wazuh.agent.enable = true;
      };
    };
  };
}
