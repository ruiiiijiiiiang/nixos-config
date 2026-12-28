{
  config,
  consts,
  helpers,
  inputs,
  lib,
  ...
}:
let
  inherit (consts)
    addresses
    ports
    vlan-ids
    ;
  inherit (helpers) getHostAddress getEnabledHosts;
  inherit (inputs.self) nixosConfigurations;
  cfg = config.custom.services.networking.router;

  dnsIps = [
    addresses.infra.vip.dns
    addresses.infra.hosts.vm-network
    addresses.infra.hosts.pi
    addresses.infra.hosts.pi-legacy
  ];
  dnsIpsV6 = [
    addresses.infra.vip.dns-v6
    addresses.infra.hosts.vm-network-v6
    addresses.infra.hosts.pi-v6
    addresses.infra.hosts.pi-legacy-v6
  ];
  dnsIpsStr = lib.concatStringsSep ", " dnsIps;
  dnsIpsV6Str = lib.concatStringsSep ", " dnsIpsV6;

  enabledHosts = getEnabledHosts nixosConfigurations;

  mkEnabledNetworkHosts =
    network: optionPath:
    lib.filterAttrs (hostName: _: lib.hasAttr hostName addresses.${network}.hosts) (
      enabledHosts optionPath
    );

  mkEnabledDmzHosts = mkEnabledNetworkHosts "dmz";

  mkHostAddresses =
    {
      hosts,
      isV6,
      network ? "dmz",
    }:
    lib.mapAttrsToList (
      hostName: _:
      getHostAddress {
        inherit hostName isV6 network;
      }
    ) hosts;

  lokiAgentHosts = mkEnabledDmzHosts [
    "custom"
    "services"
    "observability"
    "loki"
    "agent"
    "enable"
  ];

  wazuhAgentHosts = mkEnabledDmzHosts [
    "custom"
    "services"
    "security"
    "wazuh"
    "agent"
    "enable"
  ];

  trivyAgentHosts = mkEnabledDmzHosts [
    "custom"
    "services"
    "security"
    "trivy"
    "scanning"
    "enable"
  ];

  mkNftSet = ips: "{ ${lib.concatStringsSep ", " ips} }";

  serverOptionPaths = {
    loki = [
      "custom"
      "services"
      "observability"
      "loki"
      "server"
      "enable"
    ];
    wazuh = [
      "custom"
      "services"
      "security"
      "wazuh"
      "server"
      "enable"
    ];
    trivy = [
      "custom"
      "services"
      "security"
      "trivy"
      "server"
      "enable"
    ];
  };
  serverHosts = lib.mapAttrs (_: mkEnabledNetworkHosts "infra") serverOptionPaths;
  prometheusHosts = mkEnabledNetworkHosts "infra" [
    "custom"
    "services"
    "observability"
    "prometheus"
    "server"
    "enable"
  ];
  smartctlHosts = mkEnabledNetworkHosts "home" [
    "custom"
    "services"
    "observability"
    "prometheus"
    "exporters"
    "smartctl"
    "enable"
  ];

  mkInfraAddressSet =
    hosts: isV6:
    mkNftSet (mkHostAddresses {
      inherit hosts isV6;
      network = "infra";
    });

  mkDmzServiceRules =
    {
      agents,
      servers,
      tcpPorts,
    }:
    lib.optionalString (agents != { } && servers != { }) (
      lib.concatMapStrings
        (
          isV6:
          let
            family = if isV6 then "ip6" else "ip";
            sources = mkNftSet (mkHostAddresses {
              hosts = agents;
              inherit isV6;
            });
            destinations = mkInfraAddressSet servers isV6;
          in
          /* bash */ ''
            iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ${family} saddr ${sources} ${family} daddr ${destinations} tcp dport ${mkNftSet (map toString tcpPorts)} accept
          ''
        )
        [
          false
          true
        ]
    );

  mkSubnet =
    { network }:
    {
      id = vlan-ids.${network};
      subnet = addresses.${network}.network;
      pools = [ { pool = "${addresses.${network}.dhcp-min} - ${addresses.${network}.dhcp-max}"; } ];
      option-data = [
        {
          name = "routers";
          data = getHostAddress {
            inherit (config.networking) hostName;
            inherit network;
          };
        }
        {
          name = "domain-name-servers";
          data = addresses.infra.vip.dns;
        }
      ];
    };

  mkVlanNetwork =
    { subnetName, interfaceName }:
    {
      "40-${interfaceName}" = {
        matchConfig.Name = interfaceName;
        networkConfig = {
          Address = [
            "${
              getHostAddress {
                inherit (config.networking) hostName;
                network = subnetName;
              }
            }/24"
            "${
              getHostAddress {
                inherit (config.networking) hostName;
                network = subnetName;
                isV6 = true;
              }
            }/64"
          ];
          LinkLocalAddressing = "ipv6";
        };
      };
    };

  mkRadvdInterface =
    {
      interface,
      prefix,
      enablePD,
    }:
    /* bash */ ''
      interface ${interface} {
        AdvSendAdvert on;
        prefix ${prefix} {
          AdvOnLink on;
          AdvAutonomous on;
        };
        ${lib.optionalString enablePD /* bash */ ''
          prefix ::/64 {
            AdvOnLink on;
            AdvAutonomous on;
          };
        ''}
        RDNSS ${addresses.infra.vip.dns-v6} { };
      };
    '';
in
{
  options.custom.services.networking.router = with lib; {
    enable = mkEnableOption "Enable router role";
    wanInterface = mkOption {
      type = types.nullOr types.nonEmptyStr;
      default = null;
      description = "WAN interface name.";
    };
    lanInterface = mkOption {
      type = types.nullOr types.nonEmptyStr;
      default = null;
      description = "LAN interface name.";
    };
    podmanInterface = mkOption {
      type = types.str;
      default = "podman0";
      description = "Podman interface name.";
    };
    infraInterface = mkOption {
      type = types.str;
      default = "infra0";
      description = "Infra VLAN interface name.";
    };
    dmzInterface = mkOption {
      type = types.str;
      default = "dmz0";
      description = "DMZ VLAN interface name.";
    };
    wgInterface = mkOption {
      type = types.str;
      default = "wg0";
      description = "WireGuard interface name.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions =
      (lib.mapAttrsToList (service: optionPath: {
        assertion = lib.length (builtins.attrNames (enabledHosts optionPath)) <= 1;
        message = "Only one ${service} server may be enabled until clients support multiple endpoints.";
      }) serverOptionPaths)
      ++ [
        {
          assertion = cfg.wanInterface != null && cfg.lanInterface != null;
          message = "Router requires WAN and LAN interfaces.";
        }
        {
          assertion =
            let
              wanFirewall = config.networking.firewall.interfaces.${cfg.wanInterface};
            in
            lib.all (allowed: allowed == [ ]) [
              wanFirewall.allowedTCPPorts
              wanFirewall.allowedTCPPortRanges
              wanFirewall.allowedUDPPortRanges
            ]
            &&
              lib.unique wanFirewall.allowedUDPPorts
              == lib.optional config.custom.services.networking.wireguard.server.enable ports.wireguard;
          message = "Router WAN interface may only expose the WireGuard UDP port when the WireGuard server is enabled; all other WAN ports and port ranges must remain closed.";
        }
        {
          assertion =
            lib.length (
              lib.unique [
                cfg.wanInterface
                cfg.lanInterface
                cfg.podmanInterface
                cfg.infraInterface
                cfg.dmzInterface
              ]
            ) == 5;
          message = "Router interface names must all be distinct.";
        }
        {
          assertion =
            lib.hasAttrByPath [ "home" "hosts" config.networking.hostName ] addresses
            && lib.hasAttrByPath [ "infra" "hosts" config.networking.hostName ] addresses
            && lib.hasAttrByPath [ "dmz" "hosts" config.networking.hostName ] addresses;
          message = "Router hostName must exist in addresses.home/infra/dmz host maps.";
        }
      ];

    boot.kernel.sysctl = {
      "net.ipv4.ip_forward" = "1";
      "net.ipv6.conf.all.forwarding" = "1";

      "net.ipv4.conf.all.arp_ignore" = "1";
      "net.ipv4.conf.all.arp_announce" = "2";

      "net.ipv4.conf.${cfg.wanInterface}.rp_filter" = "2";
      "net.ipv4.conf.${cfg.lanInterface}.rp_filter" = "2";
      "net.ipv4.conf.${cfg.infraInterface}.rp_filter" = "2";
      "net.ipv4.conf.${cfg.dmzInterface}.rp_filter" = "2";

      "net.ipv6.conf.${cfg.wanInterface}.accept_ra" = "2";
    };

    networking = {
      useNetworkd = true;
      useDHCP = false;
      networkmanager.enable = false;

      nat = {
        enable = true;
        externalInterface = cfg.wanInterface;
        internalInterfaces = [
          cfg.lanInterface
          cfg.infraInterface
          cfg.dmzInterface
        ]
        ++ lib.optionals config.custom.services.networking.wireguard.server.enable [
          cfg.wgInterface
        ];
      };

      firewall = {
        enable = true;
        interfaces = {
          ${cfg.wanInterface} = {
            allowedTCPPorts = [ ];
            allowedUDPPorts = [ ];
          };

          ${cfg.lanInterface} = {
            allowedTCPPorts = [ ports.dns ];
            allowedUDPPorts = [
              ports.dhcp
              ports.dns
              ports.mdns
            ];
          };

          ${cfg.infraInterface} = {
            allowedTCPPorts = [ ports.dns ];
            allowedUDPPorts = [
              ports.dhcp
              ports.dns
              ports.mdns
            ];
          };

          ${cfg.dmzInterface} = {
            allowedUDPPorts = [ ports.dhcp ];
          };
        };

        extraInputRules = /* bash */ ''
          ip6 nexthdr icmpv6 accept

          iifname "${cfg.dmzInterface}" ip daddr ${addresses.infra.vip.dns} udp dport ${toString ports.dns} accept
          iifname "${cfg.dmzInterface}" ip daddr ${addresses.infra.vip.dns} tcp dport ${toString ports.dns} accept
          iifname "${cfg.dmzInterface}" ip6 daddr ${addresses.infra.vip.dns-v6} udp dport ${toString ports.dns} accept
          iifname "${cfg.dmzInterface}" ip6 daddr ${addresses.infra.vip.dns-v6} tcp dport ${toString ports.dns} accept
        '';
      };

      nftables = {
        tables.router-flow = {
          family = "inet";
          content = /* bash */ ''
            chain postrouting {
              type nat hook postrouting priority srcnat; policy accept;

              iifname "${cfg.dmzInterface}" oifname "${cfg.wanInterface}" \
                ip6 saddr ${addresses.dmz.network-v6} counter masquerade
            }

            chain forward {
              type filter hook forward priority 0; policy drop;
              ct state established,related accept

              ip6 nexthdr icmpv6 accept

              ip saddr != { ${dnsIpsStr} } oifname "${cfg.wanInterface}" udp dport { ${toString ports.dns}, ${toString ports.dot} } reject
              ip saddr != { ${dnsIpsStr} } oifname "${cfg.wanInterface}" tcp dport { ${toString ports.dns}, ${toString ports.dot} } reject
              ip6 saddr != { ${dnsIpsV6Str} } oifname "${cfg.wanInterface}" udp dport { ${toString ports.dns}, ${toString ports.dot} } reject
              ip6 saddr != { ${dnsIpsV6Str} } oifname "${cfg.wanInterface}" tcp dport { ${toString ports.dns}, ${toString ports.dot} } reject

              iifname "${cfg.lanInterface}" accept

              iifname "${cfg.infraInterface}" oifname "${cfg.wanInterface}" accept
              iifname "${cfg.infraInterface}" oifname "${cfg.podmanInterface}" accept
              iifname "${cfg.infraInterface}" oifname "${cfg.dmzInterface}" accept

              iifname "${cfg.dmzInterface}" oifname "${cfg.wanInterface}" accept
              iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ip daddr ${addresses.infra.vip.dns} udp dport ${toString ports.dns} accept
              iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ip daddr ${addresses.infra.vip.dns} tcp dport ${toString ports.dns} accept
              iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ip6 daddr ${addresses.infra.vip.dns-v6} udp dport ${toString ports.dns} accept
              iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ip6 daddr ${addresses.infra.vip.dns-v6} tcp dport ${toString ports.dns} accept
              iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ip daddr ${getHostAddress "vm-app"} tcp dport { ${toString ports.http}, ${toString ports.https} } accept
              iifname "${cfg.dmzInterface}" oifname "${cfg.infraInterface}" ip6 daddr ${
                getHostAddress {
                  hostName = "vm-app";
                  isV6 = true;
                }
              } tcp dport { ${toString ports.http}, ${toString ports.https} } accept

              # Allow DMZ agents to reach enabled Infra providers.
              ${mkDmzServiceRules {
                agents = lokiAgentHosts;
                servers = serverHosts.loki;
                tcpPorts = [ ports.loki.server ];
              }}
              ${mkDmzServiceRules {
                agents = wazuhAgentHosts;
                servers = serverHosts.wazuh;
                tcpPorts = [
                  ports.wazuh.agent.connection
                  ports.wazuh.agent.enrollment
                ];
              }}
              ${mkDmzServiceRules {
                agents = trivyAgentHosts;
                servers = serverHosts.trivy;
                tcpPorts = [ ports.trivy ];
              }}

              # Allow traffic between WireGuard peers and internal networks.
              ${lib.optionalString config.custom.services.networking.wireguard.server.enable /* bash */ ''
                iifname "${cfg.infraInterface}" oifname "${cfg.wgInterface}" accept
                iifname "${cfg.wgInterface}" oifname "${cfg.lanInterface}" accept
                iifname "${cfg.wgInterface}" oifname "${cfg.infraInterface}" accept
                iifname "${cfg.wgInterface}" oifname "${cfg.dmzInterface}" accept
                iifname "${cfg.wgInterface}" oifname "${cfg.wanInterface}" accept
                iifname "${cfg.wgInterface}" oifname "${cfg.wgInterface}" ip saddr ${addresses.wg.network} ip daddr ${addresses.wg.network} accept
                iifname "${cfg.wgInterface}" oifname "${cfg.wgInterface}" ip6 saddr ${addresses.wg.network-v6} ip6 daddr ${addresses.wg.network-v6} accept
              ''}

              # Allow Prometheus to scrape SMART exporters on the home VLAN.
              ${lib.optionalString (prometheusHosts != { } && smartctlHosts != { }) /* bash */ ''
                iifname "${cfg.infraInterface}" oifname "${cfg.lanInterface}" \
                  ip saddr ${mkInfraAddressSet prometheusHosts false} \
                  ip daddr ${addresses.home.network} \
                  tcp dport ${toString ports.prometheus.exporters.smartctl} accept

                iifname "${cfg.infraInterface}" oifname "${cfg.lanInterface}" \
                  ip6 saddr ${mkInfraAddressSet prometheusHosts true} \
                  ip6 daddr ${addresses.home.network-v6} \
                  tcp dport ${toString ports.prometheus.exporters.smartctl} accept
              ''}
            }
          '';
        };
      };
    };

    systemd.network = {
      enable = true;

      netdevs = {
        "20-${cfg.infraInterface}" = {
          netdevConfig = {
            Name = cfg.infraInterface;
            Kind = "vlan";
          };
          vlanConfig.Id = vlan-ids.infra;
        };

        "20-${cfg.dmzInterface}" = {
          netdevConfig = {
            Name = cfg.dmzInterface;
            Kind = "vlan";
          };
          vlanConfig.Id = vlan-ids.dmz;
        };
      };

      networks = lib.foldl' lib.recursiveUpdate { } [
        {
          "30-${cfg.lanInterface}" = {
            matchConfig.Name = cfg.lanInterface;
            vlan = [
              cfg.infraInterface
              cfg.dmzInterface
            ];
            networkConfig = {
              Address = [
                "${
                  getHostAddress {
                    inherit (config.networking) hostName;
                    network = "home";
                  }
                }/24"
                "${
                  getHostAddress {
                    inherit (config.networking) hostName;
                    network = "home";
                    isV6 = true;
                  }
                }/64"
              ];
              LinkLocalAddressing = "ipv6";
              DHCPPrefixDelegation = "yes";
            };
            dhcpPrefixDelegationConfig = {
              UplinkInterface = cfg.wanInterface;
              SubnetId = 0;
              Announce = "yes";
            };
          };

          "40-${cfg.wanInterface}" = {
            matchConfig.Name = cfg.wanInterface;
            networkConfig = {
              DHCP = "yes";
              IPv6AcceptRA = "yes";
            };
            dhcpV6Config = {
              PrefixDelegationHint = "::/60";
            };
          };
        }
        (mkVlanNetwork {
          subnetName = "infra";
          interfaceName = cfg.infraInterface;
        })
        (mkVlanNetwork {
          subnetName = "dmz";
          interfaceName = cfg.dmzInterface;
        })
      ];
    };

    services = {
      avahi = {
        enable = true;
        nssmdns4 = true;
        nssmdns6 = true;

        settings = {
          reflector.enable-reflector = true;
          server = {
            use-ipv6 = true;
            allow-interfaces = [
              cfg.lanInterface
              cfg.infraInterface
            ];
          };
        };
      };

      kea = {
        dhcp4 = {
          enable = true;
          settings = {
            interfaces-config = {
              interfaces = [
                cfg.lanInterface
                cfg.infraInterface
                cfg.dmzInterface
              ];
            };
            valid-lifetime = 86400;
            subnet4 = map (network: mkSubnet { inherit network; }) [
              "home"
              "infra"
              "dmz"
            ];
          };
        };
      };

      radvd = {
        enable = true;
        config = lib.concatStringsSep "\n" [
          (mkRadvdInterface {
            interface = cfg.lanInterface;
            prefix = addresses.home.network-v6;
            enablePD = true;
          })
          (mkRadvdInterface {
            interface = cfg.infraInterface;
            prefix = addresses.infra.network-v6;
            enablePD = false;
          })
          (mkRadvdInterface {
            interface = cfg.dmzInterface;
            prefix = addresses.dmz.network-v6;
            enablePD = false;
          })
        ];
      };
    };
  };
}
