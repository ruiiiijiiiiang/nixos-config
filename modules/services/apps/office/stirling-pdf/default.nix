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
    oci-uids
    ;
  inherit (helpers) mkVirtualHost;
  cfg = config.custom.services.apps.office.stirling-pdf;
  fqdn = "${subdomains.${config.networking.hostName}.stirlingpdf}.${domain}";
in
{
  options.custom.services.apps.office.stirling-pdf = with lib; {
    enable = mkEnableOption "Enable Stirling-PDF";
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers = {
      stirling-pdf = {
        image = "docker.io/stirlingtools/stirling-pdf:latest";
        ports = [ "${addresses.localhost}:${toString ports.stirlingpdf}:${toString ports.stirlingpdf}" ];
        environment = {
          PUID = toString oci-uids.nobody;
          GUID = toString oci-uids.nobody;
          SECURITY_ENABLELOGIN = "false";
          JAVA_TOOL_OPTIONS = "-Xms128m -Xmx512m -XX:MaxMetaspaceSize=128m";
        };
        labels = {
          "io.containers.autoupdate" = "registry";
        };
        extraOptions = [
          "--memory=768m"
          "--memory-swap=768m"
        ];
      };
    };

    services.nginx.virtualHosts."${fqdn}" = mkVirtualHost {
      inherit fqdn;
      port = ports.stirlingpdf;
    };
  };
}
