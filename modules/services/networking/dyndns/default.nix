{
  secretsDir,
  config,
  consts,
  lib,
  ...
}:
let
  inherit (consts) endpoints;
  cfg = config.custom.services.networking.dyndns;
in
{
  options.custom.services.networking.dyndns = with lib; {
    enable = mkEnableOption "Enable dynamic DNS";
  };

  config = lib.mkIf cfg.enable {
    age.secrets = {
      cloudflare-dns-token = {
        file = secretsDir + "/networking/cloudflare/dns-token.age";
      };
    };

    services.cloudflare-dyndns = {
      enable = true;
      apiTokenFile = config.age.secrets.cloudflare-dns-token.path;
      domains = [ endpoints.vpn-server ];
      ipv6 = true;
      proxied = false;
    };

    systemd.services.cloudflare-dyndns = {
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "30s";
      };
    };
  };
}
