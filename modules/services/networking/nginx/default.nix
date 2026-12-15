{
  secretsDir,
  config,
  consts,
  helpers,
  lib,
  ...
}:
let
  inherit (consts)
    email
    addresses
    domain
    ports
    ;
  inherit (helpers) getEnabledServices;
  cfg = config.custom.services.networking.nginx;
  accessLogEnabled = config.custom.services.observability.loki.agent.enable;
  accessLog = "/var/log/nginx/request-issues.log";
  subdomainList = lib.unique (
    lib.attrValues (getEnabledServices {
      inherit config;
    })
  );
  acmeFqdns = lib.unique (map (name: "${name}.${domain}") subdomainList ++ cfg.additionalFqdns);
in
{
  options.custom.services.networking.nginx = with lib; {
    enable = mkEnableOption "Enable Nginx reverse proxy";
    additionalFqdns = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Additional FQDNs for which Nginx obtains ACME certificates.";
    };
  };

  config = lib.mkIf cfg.enable {
    age.secrets = {
      cloudflare-token = {
        file = secretsDir + "/networking/cloudflare/nginx-token.age";
        owner = "acme";
        group = "acme";
        mode = "440";
      };
    };

    services = {
      nginx = {
        enable = true;
        recommendedProxySettings = true;
        recommendedTlsSettings = true;
        recommendedGzipSettings = true;
        recommendedOptimisation = true;

        appendHttpConfig = /* nginx */ ''
          ${lib.optionalString accessLogEnabled /* nginx */ ''
            # Nginx reports request time in seconds with millisecond precision.
            map $request_time $log_slow_request {
              default 0;
              ~^[1-9] 1;
            }

            map "$status:$log_slow_request" $log_request_issue {
              default 0;
              ~^5     1;
              ~:1$    1;
            }

            log_format request_issues escape=json
              '{"timestamp":"$time_iso8601","vhost":"$server_name",'
              '"status":"$status","upstream_status":"$upstream_status",'
              '"request_time":"$request_time","upstream_response_time":"$upstream_response_time",'
              '"slow":$log_slow_request}';

            access_log /var/log/nginx/access.log combined;
            access_log ${accessLog} request_issues if=$log_request_issue;
          ''}

          allow ${addresses.localhost};
          allow ${addresses.localhost-v6};
          allow ${addresses.home.network};
          allow ${addresses.home.network-v6};
          allow ${addresses.infra.network};
          allow ${addresses.infra.network-v6};
          allow ${addresses.dmz.network};
          allow ${addresses.dmz.network-v6};
          allow ${addresses.wg.network};
          allow ${addresses.wg.network-v6};
          allow ${addresses.podman.network};
          allow ${addresses.podman.network-v6};
          deny all;

          ${lib.optionalString config.custom.services.observability.prometheus.exporters.nginx.enable ''
            server {
              listen ${addresses.localhost}:${toString ports.nginx.stub};
              server_name localhost;
              location /stub_status {
                stub_status on;
                access_log off;
                allow ${addresses.localhost};
                deny all;
              }
            }
          ''}

          ${lib.optionalString config.custom.services.apps.tools.microbin.enable ''
            limit_req_zone $binary_remote_addr zone=microbin_req_limit:10m rate=1r/s;
            limit_conn_zone $binary_remote_addr zone=microbin_conn_limit:10m;
          ''}

          ${lib.optionalString config.custom.services.apps.web.website.enable ''
            limit_req_zone $binary_remote_addr zone=website_req_limit:10m rate=1r/s;
            limit_conn_zone $binary_remote_addr zone=website_conn_limit:10m;
          ''}
        '';

        virtualHosts."_" = {
          default = true;
          rejectSSL = true;
          locations."/".return = "444";
        };
      };
    };

    environment.etc."alloy/loki-nginx-access.alloy" = lib.mkIf accessLogEnabled {
      text = /* alloy */ ''
        loki.source.file "nixos_nginx_access" {
          targets = [{
            __path__ = "${accessLog}",
            host     = "${config.networking.hostName}",
            job      = "nginx-access",
          }]
          forward_to = [loki.process.nixos_nginx_access.receiver]
        }

        loki.process "nixos_nginx_access" {
          forward_to = [loki.write.nixos_loki_remote.receiver]

          stage.json {
            expressions = { timestamp = "timestamp" }
          }

          stage.timestamp {
            source            = "timestamp"
            format            = "RFC3339"
            action_on_failure = "skip"
          }
        }
      '';
    };

    users.users.nginx = {
      isSystemUser = true;
      group = "nginx";
      extraGroups = [ "acme" ];
    };

    security.acme = {
      acceptTerms = true;
      defaults.email = email;
      certs = lib.genAttrs acmeFqdns (fqdn: {
        domain = fqdn;
        dnsProvider = "cloudflare";
        dnsResolver = "${addresses.infra.vip.dns}:${toString ports.dns}";
        environmentFile = config.age.secrets.cloudflare-token.path;
        group = "nginx";
        reloadServices = [ "nginx" ];
        extraLegoFlags = [ "--dns.propagation.wait=30s" ];
        extraLegoRenewFlags = [ "--ari-disable" ];
      });
    };

    systemd.services =
      lib.genAttrs (map (fqdn: "acme-${fqdn}") acmeFqdns) (_: {
        environment.LEGO_DISABLE_CNAME_SUPPORT = "true";
      })
      // lib.optionalAttrs accessLogEnabled {
        alloy.serviceConfig.SupplementaryGroups = [ config.services.nginx.group ];
      };
  };
}
