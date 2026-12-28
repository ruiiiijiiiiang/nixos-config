{
  secretsDir,
  consts,
  config,
  lib,
  osConfig,
  ...
}:
let
  inherit (config) home;
  inherit (consts) ports endpoints task-schedules;
  flakePath = "${home.homeDirectory}/nixos-config";
  cfg = config.custom.home.development;
in
{
  options.custom.home.development = with lib; {
    enable = mkEnableOption "Enable development configs";
  };

  config = lib.mkIf cfg.enable {
    age.secrets = {
      copilot-mcp-config = {
        file = secretsDir + "/personal/copilot/mcp-config.age";
        path = "${home.homeDirectory}/.copilot/mcp-config.json";
      };
      gemini-mcp-config = {
        file = secretsDir + "/personal/gemini/mcp-config.age";
        path = "${home.homeDirectory}/.gemini/config/mcp_config.json";
      };
      opencode-config = {
        file = secretsDir + "/personal/opencode/config.age";
        path = "${home.homeDirectory}/.config/opencode/opencode.jsonc";
      };
      nix-conf = {
        file = secretsDir + "/personal/nix/nix.conf.age";
        path = "${home.homeDirectory}/.config/nix/nix.conf";
      };
      fish-env-aws = {
        file = secretsDir + "/personal/fish/env.aws.age";
        path = "${home.homeDirectory}/.config/fish/conf.d/aws-secrets.fish";
      };
      fish-env-cloudflare = {
        file = secretsDir + "/personal/fish/env.cloudflare.age";
        path = "${home.homeDirectory}/.config/fish/conf.d/cloudflare-secrets.fish";
      };
    };

    programs = {
      nh = {
        enable = true;
        flake = flakePath;
        clean = {
          enable = true;
          dates = task-schedules.workstation.nh-clean;
        };
      };

      ssh = {
        enable = true;
        enableDefaultConfig = false;
        settings = {
          "forgejo" = {
            hostname = endpoints.private-repo;
            user = "git";
            port = ports.forgejo.ssh;
          };
          "*" = {
            identityFile = "~/.ssh/id_ed25519";
          };
        };
      };
    };

    fonts.fontconfig.enable = false;

    systemd.user.services.niri-mandara = lib.mkIf osConfig.programs.mandara.enable {
      Unit = {
        Description = "Mandara Shell for the Niri (Mandara) session";
        Requisite = [ "niri.service" ];
        PartOf = [ "niri.service" ];
        After = [ "niri.service" ];
        ConditionEnvironment = [
          "WAYLAND_DISPLAY"
          "NIRI_CONFIG=${home.homeDirectory}/.config/niri/config-mandara.kdl"
        ];
      };
      Service = {
        ExecStart = lib.getExe osConfig.programs.mandara.package;
        KillMode = "mixed";
        Restart = "on-failure";
      };
    };

    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        "application/pdf" = "okularApplication_pdf.desktop";
        "application/epub+zip" = "okularApplication_epub.desktop";
        "application/x-cbz" = "okularApplication_comicbook.desktop";
        "application/x-cbr" = "okularApplication_comicbook.desktop";

        "application/x-7z-compressed" = "org.kde.ark.desktop";
        "application/x-rar" = "org.kde.ark.desktop";
        "application/vnd.rar" = "org.kde.ark.desktop";
        "application/x-tar" = "org.kde.ark.desktop";
        "application/zip" = "org.kde.ark.desktop";

        "image/gif" = "org.kde.gwenview.desktop";
        "image/jpeg" = "org.kde.gwenview.desktop";
        "image/png" = "org.kde.gwenview.desktop";
        "image/webp" = "org.kde.gwenview.desktop";
        "image/svg+xml" = "org.kde.gwenview.desktop";

        "application/json" = "dev.zed.Zed.desktop";
        "application/toml" = "dev.zed.Zed.desktop";
        "application/xml" = "dev.zed.Zed.desktop";
        "text/csv" = "dev.zed.Zed.desktop";
        "text/markdown" = "dev.zed.Zed.desktop";
        "text/plain" = "dev.zed.Zed.desktop";
        "text/yaml" = "dev.zed.Zed.desktop";

        "text/html" = "vivaldi-stable.desktop";
        "x-scheme-handler/http" = "vivaldi-stable.desktop";
        "x-scheme-handler/https" = "vivaldi-stable.desktop";
        "x-scheme-handler/about" = "vivaldi-stable.desktop";
        "x-scheme-handler/unknown" = "vivaldi-stable.desktop";

        "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
        "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
      };
    };
  };
}
