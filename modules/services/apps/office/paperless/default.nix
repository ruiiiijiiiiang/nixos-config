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
    timeZone
    addresses
    domain
    subdomains
    ports
    oci-uids
    ;
  inherit (helpers) mkOciUser mkVirtualHost mkNotifyService;
  cfg = config.custom.services.apps.office.paperless;
  fqdn = "${subdomains.${config.networking.hostName}.paperless}.${domain}";
in
{
  options.custom.services.apps.office.paperless = with lib; {
    enable = mkEnableOption "Enable Paperless-ngx";
    storagePath = mkOption {
      type = types.str;
      description = "Path to store Paperless-ngx data.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/" cfg.storagePath;
        message = "custom.services.apps.office.paperless.storagePath must be an absolute path string.";
      }
    ];

    age.secrets = {
      paperless-env.file = secretsDir + "/apps/paperless/env.age";
      # POSTGRES_DB
      # POSTGRES_USER
      # POSTGRES_PASSWORD
      # PAPERLESS_DBNAME
      # PAPERLESS_DBUSER
      # PAPERLESS_DBPASS
      # PAPERLESS_ADMIN_USER
      # PAPERLESS_ADMIN_PASSWORD
      # PAPERLESS_SOCIALACCOUNT_PROVIDERS
    };

    virtualisation.oci-containers.containers = {
      paperless-postgres = {
        image = "docker.io/library/postgres:16";
        ports = [ "${addresses.localhost}:${toString ports.paperless}:8000" ];
        environmentFiles = [ config.age.secrets.paperless-env.path ];
        volumes = [ "/var/lib/paperless/postgres:/var/lib/postgresql/data" ];
        labels = {
          "io.containers.autoupdate" = "registry";
        };
      };

      paperless-redis = {
        image = "docker.io/library/redis:latest";
        cmd = [ "redis-server" ];
        dependsOn = [ "paperless-postgres" ];
        networks = [ "container:paperless-postgres" ];
        extraOptions = [ "--tmpfs=/data" ];
        labels = {
          "io.containers.autoupdate" = "registry";
        };
      };

      paperless-app = {
        image = "ghcr.io/paperless-ngx/paperless-ngx:latest";
        dependsOn = [ "paperless-postgres" ];
        networks = [ "container:paperless-postgres" ];
        volumes = [
          "${cfg.storagePath}/paperless/log:/usr/src/paperless/log"
          "${cfg.storagePath}/paperless/media:/usr/src/paperless/media"
          "${cfg.storagePath}/paperless/consume:/usr/src/paperless/consume"
          "${cfg.storagePath}/paperless/data/data:/usr/src/paperless/data"
        ];

        environment = {
          PAPERLESS_REDIS = "redis://${addresses.localhost}:${toString ports.redis}";
          PAPERLESS_DBHOST = addresses.localhost;
          PAPERLESS_URL = "https://${fqdn}";
          PAPERLESS_TIME_ZONE = timeZone;
          PAPERLESS_FILENAME_FORMAT = "{{ created_year }}/{{ correspondent }}/{{ title }}";

          PAPERLESS_OCR_CLEAN = "clean";
          PAPERLESS_OCR_DESKEW = "true";
          PAPERLESS_OCR_LANGUAGE = "eng";

          PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
          PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS = "true";
          PAPERLESS_SOCIAL_AUTO_SIGNUP = "true";

          USERMAP_UID = toString oci-uids.paperless;
          USERMAP_GID = toString oci-uids.paperless;
        };
        environmentFiles = [ config.age.secrets.paperless-env.path ];
      };
    };

    systemd = {
      tmpfiles.rules = [
        "d ${cfg.storagePath}/paperless 0700 ${toString oci-uids.paperless} ${toString oci-uids.paperless} - -"
        "d ${cfg.storagePath}/paperless/log 0700 ${toString oci-uids.paperless} ${toString oci-uids.paperless} - -"
        "d ${cfg.storagePath}/paperless/media 0700 ${toString oci-uids.paperless} ${toString oci-uids.paperless} - -"
        "d ${cfg.storagePath}/paperless/consume 0700 ${toString oci-uids.paperless} ${toString oci-uids.paperless} - -"
        "d ${cfg.storagePath}/paperless/data 0700 ${toString oci-uids.paperless} ${toString oci-uids.paperless} - -"
        "d ${cfg.storagePath}/paperless/data/data 0700 ${toString oci-uids.paperless} ${toString oci-uids.paperless} - -"
        "d /var/lib/paperless/postgres 0700 ${toString oci-uids.postgres} ${toString oci-uids.postgres} - -"
      ];

      services.podman-paperless-postgres = mkNotifyService { timeout = 600; };
    };

    users = mkOciUser "paperless";

    services.nginx.virtualHosts."${fqdn}" = mkVirtualHost {
      inherit fqdn;
      port = ports.paperless;
      extraConfig = ''
        client_max_body_size 500M;
      '';
    };

    custom.services.infra.proton-drive.uploads = {
      paperless = {
        sourcePaths = [ "${cfg.storagePath}/paperless/media/documents/originals" ];
        remotePath = "paperless";
      };
    };
  };
}
