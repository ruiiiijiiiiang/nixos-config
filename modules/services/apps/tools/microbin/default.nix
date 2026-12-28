{
  config,
  consts,
  helpers,
  lib,
  ...
}:
let
  inherit (consts)
    addresses
    domain
    subdomains
    ports
    ;
  inherit (helpers) mkVirtualHost;
  inherit (config.custom.services) security;
  cfg = config.custom.services.apps.tools.microbin;
  fqdn = "${subdomains.${config.networking.hostName}.microbin}.${domain}";
in
{
  options.custom.services.apps.tools.microbin = with lib; {
    enable = mkEnableOption "Enable MicroBin";
  };

  config = lib.mkIf cfg.enable {
    services = {
      microbin = {
        enable = true;
        settings = {
          MICROBIN_BIND = addresses.localhost;
          MICROBIN_PORT = ports.microbin;
        };
      };

      nginx = {
        appendHttpConfig = /* nginx */ ''
          limit_req_zone $binary_remote_addr zone=microbin_req_limit:10m rate=1r/s;
          limit_conn_zone $binary_remote_addr zone=microbin_conn_limit:10m;
        '';

        virtualHosts."${fqdn}" = mkVirtualHost {
          inherit fqdn;
          port = ports.microbin;
          krawlProtection = security.krawl.enable && security.crowdsec.enable;
          extraConfig = /* nginx */ ''
            allow all;
            limit_req zone=microbin_req_limit burst=10 nodelay;
            limit_conn microbin_conn_limit 20;

            keepalive_timeout 10;
            send_timeout 10;
            server_tokens off;

            client_max_body_size 10m;
            client_body_buffer_size 128k;

            add_header Referrer-Policy "no-referrer-when-downgrade" always;
            add_header Content-Security-Policy "default-src 'self' http: https: data: blob: 'unsafe-inline'" always;
            add_header X-Frame-Options "SAMEORIGIN" always;
            add_header X-XSS-Protection "1; mode=block" always;
            add_header X-Content-Type-Options "nosniff" always;
          '';
        };
      };
    };
  };
}
