{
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
    endpoints
    subdomains
    ports
    task-schedules
    ;
  inherit (helpers) getHostAddress mkVirtualHost;
  cfg = config.custom.services.networking.dns;
  fqdn = "${subdomains.${config.networking.hostName}.pihole}.${domain}";

  getFullExtraHosts =
    let
      inherit (lib)
        attrValues
        concatStringsSep
        foldl'
        mapAttrsToList
        filter
        hasSuffix
        removeSuffix
        ;
      hostNameBase = hostName: if hasSuffix "-v6" hostName then removeSuffix "-v6" hostName else hostName;
      hostFqdns =
        hostName: map (sub: "${sub}.${domain}") (attrValues (subdomains.${hostNameBase hostName} or { }));
      hostEntry =
        hostName: ip:
        let
          fqdns = hostFqdns hostName;
        in
        if fqdns == [ ] then "" else "${ip} ${concatStringsSep " " fqdns}";

      targetNetworks = [
        "dmz"
        "infra"
      ];
      allHosts = foldl' (acc: net: (addresses.${net}.hosts or { }) // acc) { } targetNetworks;
      generatedEntries = mapAttrsToList hostEntry allHosts;

      manualEntries = [
        "${
          getHostAddress {
            hostName = "vm-network";
            network = "home";
          }
        } ${endpoints.vpn-server}"
        "${
          getHostAddress {
            hostName = "vm-network";
            network = "home";
            isV6 = true;
          }
        } ${endpoints.vpn-server}"
      ];
    in
    concatStringsSep "\n" (filter (s: s != "") (generatedEntries ++ manualEntries));

  unboundLocalData = lib.unique (
    lib.concatMap (
      entry:
      let
        fields = lib.splitString " " entry;
        ip = builtins.head fields;
        recordType = if lib.hasInfix ":" ip then "AAAA" else "A";
      in
      map (fqdn: "\"${fqdn}. 60 IN ${recordType} ${ip}\"") (builtins.tail fields)
    ) (lib.splitString "\n" getFullExtraHosts)
  );

  checkDnsHealthScript = pkgs.writeShellApplication {
    name = "check_dns_health";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      dnsutils
    ];
    text = /* bash */ ''
      domains=("google.com" "cloudflare.com" "microsoft.com" "amazon.com")

      for domain in "''${domains[@]}"; do
        result=$(dig @127.0.0.1 "$domain" A +short +time=1 +tries=1 2>/dev/null || true)
        if [[ -n "$result" ]]; then
          first_line=$(echo "$result" | head -n 1)

          if [[ "$first_line" =~ ^[0-9.]+$ ]]; then
            exit 0
          fi
        fi
      done
      exit 1
    '';
  };
in
{
  options.custom.services.networking.dns = with lib; {
    enable = mkEnableOption "Enable Unbound + Pi-hole DNS";
    interface = mkOption {
      type = types.nullOr types.nonEmptyStr;
      default = null;
      description = "Interface name for DNS and VIP.";
    };

    vrrp = {
      enable = mkEnableOption "Enable VRRP high availability";
      state = mkOption {
        type = types.enum [
          "MASTER"
          "BACKUP"
        ];
        default = "BACKUP";
        description = "Initial VRRP state (MASTER or BACKUP).";
      };
      priority = mkOption {
        type = types.int;
        default = 90;
        description = "VRRP priority (higher wins).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.interface != null;
        message = "DNS requires interface.";
      }
      {
        assertion = (!cfg.vrrp.enable) || (cfg.vrrp.priority >= 1 && cfg.vrrp.priority <= 254);
        message = "DNS VRRP priority must be between 1 and 254.";
      }
      {
        assertion =
          (!cfg.vrrp.enable) || lib.hasAttrByPath [ "infra" "hosts" config.networking.hostName ] addresses;
        message = "DNS VRRP requires hostName to exist in addresses.infra.hosts.";
      }
    ];

    networking = {
      nameservers = [ addresses.localhost ];
      extraHosts = getFullExtraHosts;

      firewall = {
        extraInputRules = lib.mkIf cfg.vrrp.enable ''
          iifname "${cfg.interface}" meta l4proto { vrrp, ah } accept
        '';
        interfaces."${cfg.interface}" = {
          allowedTCPPorts = [ ports.dns ];
          allowedUDPPorts = [ ports.dns ];
        };
      };
    };

    environment.systemPackages = with pkgs; [ dnsutils ];

    services = {
      unbound = {
        enable = true;
        settings = {
          server = {
            interface = [
              addresses.localhost
              addresses.localhost-v6
            ];
            port = ports.unbound;
            access-control = [
              "${addresses.localhost}/8 allow"
              "${addresses.localhost-v6}/128 allow"
            ];

            qname-minimisation = true;
            prefetch = true;
            prefetch-key = true;
            do-not-query-localhost = false;
            hide-identity = true;
            hide-version = true;
            prefer-ip6 = true;

            private-domain = [ domain ];
            domain-insecure = [ domain ];
            local-zone = [ "\"${domain}\" transparent" ];
            local-data = unboundLocalData;
          };

          forward-zone = [
            {
              name = ".";
              forward-tls-upstream = true;
              forward-addr = [
                "9.9.9.9@${toString ports.dot}#dns.quad9.net"
                "149.112.112.112@${toString ports.dot}#dns.quad9.net"
                "2620:fe::fe@${toString ports.dot}#dns.quad9.net"
                "2620:fe::9@${toString ports.dot}#dns.quad9.net"
              ];
            }
          ];
        };
      };

      resolved.enable = false;

      pihole-ftl = {
        enable = true;
        openFirewallDNS = false;
        settings = {
          dns = {
            upstreams = [ "${addresses.localhost}#${toString ports.unbound}" ];
            listeningMode = "ALL";
          };
          privacy.privacyLevel = 0;
          dns.rateLimit = {
            count = 0;
            interval = 0;
          };
        };
        lists = [
          {
            url = "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/multi.txt";
            description = "HaGeZi normal";
            type = "block";
          }
          {
            url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
            description = "Steven Black";
            type = "block";
          }
          {
            url = "https://v.firebog.net/hosts/AdguardDNS.txt";
            description = "AdguardDNS";
            type = "block";
          }
          {
            url = "https://v.firebog.net/hosts/Easyprivacy.txt";
            description = "Easyprivacy";
            type = "block";
          }
          {
            url = "https://v.firebog.net/hosts/Admiral.txt";
            description = "Admiral";
            type = "block";
          }
          {
            url = "https://adaway.org/hosts.txt";
            description = "adaway";
            type = "block";
          }
        ];
      };

      pihole-web = {
        enable = true;
        hostName = fqdn;
        ports = [ "${addresses.localhost}:${toString ports.pihole}o" ];
      };

      nginx.virtualHosts."${fqdn}" = mkVirtualHost {
        inherit fqdn;
        port = ports.pihole;
      };

      keepalived = lib.mkIf cfg.vrrp.enable {
        enable = true;

        vrrpScripts.check_dns_health = {
          script = "${checkDnsHealthScript}/bin/check_dns_health";
          interval = 5;
          weight = -20;
          fall = 2;
          rise = 2;
        };

        vrrpInstances.dns_ha = {
          inherit (cfg) interface;
          inherit (cfg.vrrp) state priority;
          virtualRouterId = 53;
          virtualIps = [
            { addr = addresses.infra.vip.dns; }
          ];
          extraConfig = ''
            virtual_ipaddress_excluded {
              ${addresses.infra.vip.dns-v6} dev ${cfg.interface}
            }
          '';
          trackScripts = [ "check_dns_health" ];
          unicastSrcIp = getHostAddress {
            inherit (config.networking) hostName;
            network = "infra";
          };
          unicastPeers =
            let
              allNodes = [
                (getHostAddress {
                  hostName = "vm-network";
                  network = "infra";
                })
                (getHostAddress "pi")
                (getHostAddress "pi-legacy")
              ];
            in
            lib.filter (ip: ip != config.services.keepalived.vrrpInstances.dns_ha.unicastSrcIp) allNodes;
        };
      };
    };

    systemd = {
      services.pihole-ftl.restartTriggers = [
        config.networking.extraHosts
      ];

      services.pihole-update-gravity = {
        description = "Update Pi-hole Gravity";
        after = [ "pihole-ftl.service" ];
        requires = [ "pihole-ftl.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStartPre = "${pkgs.coreutils}/bin/sleep 30";
          ExecStart = "${pkgs.bash}/bin/bash ${config.services.pihole-ftl.pihole}/bin/pihole -g";
        };
      };

      timers.pihole-update-gravity = {
        description = "Timer to update Pi-hole Gravity weekly";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = task-schedules.vm-network.pihole-update-gravity;
          Persistent = true;
          RandomizedDelaySec = "5m";
        };
      };
    };

    users = {
      users.keepalived_script = lib.mkIf cfg.vrrp.enable {
        isSystemUser = true;
        group = "keepalived_script";
        description = "User for Keepalived health checks";
      };

      groups.keepalived_script = lib.mkIf cfg.vrrp.enable { };
    };
  };
}
