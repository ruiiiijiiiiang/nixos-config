{
  secretsDir,
  config,
  consts,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  inherit (consts)
    addresses
    domain
    subdomains
    ports
    oci-uids
    ;
  inherit (helpers) mkOciUser mkVirtualHost;
  cfg = config.custom.services.security.krawl;
  fqdn = "${subdomains.${config.networking.hostName}.krawl}.${domain}";
  dashboardPath = "/krawl-honeypot-dashboard";
  syncName = "krawl-crowdsec";
  decisionsFile = "/var/lib/${syncName}/nginx.geo";
in
{
  options.custom.services.security.krawl = with lib; {
    enable = mkEnableOption "Enable Krawl";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      age.secrets = {
        krawl-env.file = secretsDir + "/security/krawl/env.age";
        # KRAWL_DASHBOARD_PASSWORD
      };

      virtualisation.oci-containers.containers = {
        krawl = {
          image = "ghcr.io/blessedrebus/krawl:latest";
          ports = [ "${addresses.localhost}:${toString ports.krawl}:5000" ];
          volumes = [ "/var/lib/krawl:/app/data" ];
          environment = {
            KRAWL_DASHBOARD_SECRET_PATH = dashboardPath;
          };
          environmentFiles = [ config.age.secrets.krawl-env.path ];
          labels = {
            "io.containers.autoupdate" = "registry";
          };
        };
      };

      users = mkOciUser "krawl";

      systemd = {
        tmpfiles.rules = [
          "d /var/lib/krawl 0700 ${toString oci-uids.krawl} ${toString oci-uids.krawl} - -"
        ];
      };

      services = {
        nginx.virtualHosts."${fqdn}" = mkVirtualHost {
          inherit fqdn;
          port = ports.krawl;
        };
      };
    })
    (lib.mkIf (cfg.enable && config.custom.services.security.crowdsec.enable) {
      assertions = [
        {
          assertion = config.services.crowdsec.settings.config.api.server.enable;
          message = "Krawl web enforcement requires a local CrowdSec API.";
        }
      ];
      services.nginx = {
        appendHttpConfig = /* nginx */ ''
          geo $krawl_banned {
            default 0;
            include ${decisionsFile};
          }
        '';
      };

      systemd = {
        tmpfiles.rules = [
          "d /var/lib/${syncName} 0755 root root - -"
          "f ${decisionsFile} 0644 root root - -"
        ];

        services.${syncName} = {
          description = "Import Krawl attacker decisions and update Nginx";
          after = [
            "crowdsec.service"
            "podman-krawl.service"
            "nginx.service"
          ];
          requires = [ "crowdsec.service" ];
          path = [
            config.services.crowdsec.package
            config.systemd.package
          ];
          serviceConfig = {
            Type = "oneshot";
            TimeoutStartSec = "3min";
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            StateDirectory = syncName;
            ExecStart = lib.escapeShellArgs [
              (lib.getExe pkgs.python3)
              "${./crowdsec-sync.py}"
              "http://${addresses.localhost}:${toString ports.krawl}${dashboardPath}/api/export-ips"
              decisionsFile
            ];
          };
        };

        timers.${syncName} = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "2min";
            OnUnitInactiveSec = "15min";
          };
        };
      };
    })
  ];
}
