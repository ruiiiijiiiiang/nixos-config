{
  secretsDir,
  config,
  consts,
  lib,
  ...
}:
let
  inherit (config.networking) hostName;
  inherit (config.custom.services)
    apps
    infra
    observability
    security
    ;
  inherit (consts) username task-schedules;
  inherit (lib) optional optionals;
  cfg = infra.restic;

  servicePaths = optionals security.wazuh.server.enable [
    "/var/ossec/etc"
    "/var/lib/wazuh-certificates"
    "/var/lib/wazuh-credentials"
  ];

  serviceExcludes =
    optionals apps.ai.llm.enable [
      "/var/lib/ollama/.ollama/models"
      "/var/lib/open-webui/cache"
    ]
    ++ optional apps.development.forgejo.enable "/var/lib/forgejo/cache"
    ++ optionals apps.media.immich.enable [
      "/var/lib/immich/model-cache"
      "/var/lib/immich/server-cache"
      "${apps.media.immich.storagePath}/immich/thumbs"
      "${apps.media.immich.storagePath}/immich/encoded-video"
    ]
    ++ optionals apps.tools.arr.enable [
      "/var/lib/lidarr/config/logs"
      "/var/lib/radarr/config/logs"
      "/var/lib/sonarr/config/logs"
      "/var/lib/prowlarr/config/logs"
      "/var/lib/bazarr/config/log"
    ]
    ++ optionals (
      infra.podman.enable && infra.podman.autoBackup.enable
    ) infra.podman.autoBackup.databasePaths
    ++ optionals observability.grafana.enable [
      "${config.services.grafana.dataDir}/plugins"
      "${config.services.grafana.dataDir}/data/log"
      "${config.services.grafana.dataDir}/data/unified-search"
    ]
    ++ optional observability.loki.server.enable config.services.loki.dataDir
    ++ optional observability.prometheus.server.enable "/var/lib/${config.services.prometheus.stateDir}";

  sharedConfig = {
    initialize = true;
    passwordFile = config.age.secrets.restic-password.path;

    paths = [
      "/etc/ssh/ssh_host_*"
      "/home/${username}/.ssh/id_*"
      "/var/lib"
    ]
    ++ cfg.extraPaths
    ++ servicePaths;

    exclude = [
      "/var/lib/containers"
      "/var/lib/systemd"
      "/var/lib/machines"
      "/var/lib/swapfile"
      "**/.cache"
      "**/*.db-shm"
      "**/*.db-wal"
      "**/diagnostic.data/**"
      "**/*.tmp"
    ]
    ++ serviceExcludes;

    extraBackupArgs = [ "--exclude-caches" ];
  };

  protonConfig = {
    inherit (sharedConfig) passwordFile;
    repository = "rclone:proton-drive:backup/restic-repo-${hostName}";
    rcloneConfigFile = config.age.secrets.rclone-conf.path;
    rcloneOptions = {
      low-level-retries = "10";
      transfers = "1";
      checkers = "1";
      tpslimit = "1";
      protondrive-enable-caching = "false";
      timeout = "10m";
      contimeout = "2m";
      protondrive-replace-existing-draft = "true";
    };
    extraOptions = [ "rclone.connections=2" ];
  };
in
{
  options.custom.services.infra.restic = with lib; {
    enable = mkEnableOption "Enable Restic config";
    repo = mkOption {
      type = types.str;
      description = "Base path to store the Restic repository.";
    };
    extraPaths = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Additional paths included in both the local and remote backups.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/" cfg.repo;
        message = "custom.services.infra.restic.repo must be an absolute path.";
      }
      {
        assertion = lib.all (p: lib.hasPrefix "/" p) cfg.extraPaths;
        message = "custom.services.infra.restic.extraPaths must contain only absolute paths.";
      }
      {
        assertion = lib.all (p: lib.hasPrefix "/" p) serviceExcludes;
        message = "Service paths excluded from Restic must be absolute.";
      }
    ];

    age.secrets = {
      restic-password.file = secretsDir + "/infra/restic/password.age";
      rclone-conf.file = secretsDir + "/infra/restic/rclone.conf.age";
    };

    services.restic.backups = {
      "data-local" = sharedConfig // {
        repository = "${cfg.repo}/restic-repo";
        timerConfig = {
          OnCalendar = task-schedules.${hostName}.restic-backup;
        };
        pruneOpts = [
          "--keep-daily 3"
          "--keep-weekly 1"
          "--keep-monthly 1"
        ];
      };

      "data-proton" =
        sharedConfig
        // protonConfig
        // {
          extraBackupArgs = sharedConfig.extraBackupArgs ++ [
            "--pack-size"
            "8"
          ];
          timerConfig = {
            OnCalendar = task-schedules.${hostName}.restic-backup-remote;
            Persistent = true;
          };
        };

      "data-proton-maintenance" = protonConfig // {
        createWrapper = false;
        timerConfig = {
          OnCalendar = task-schedules.${hostName}.restic-maintenance-remote;
        };
        pruneOpts = [
          "--keep-daily 3"
          "--keep-weekly 1"
          "--keep-monthly 1"
          "--pack-size 8"
        ];
        runCheck = true;
      };
    };

    systemd = {
      services = {
        restic-backups-data-proton.unitConfig.RequiresMountsFor = cfg.extraPaths ++ servicePaths;
        restic-backups-data-proton-maintenance.after = [ "restic-backups-data-proton.service" ];
      };
      tmpfiles.rules = [
        "d ${cfg.repo} 0755 - - - -"
      ];
    };
  };
}
