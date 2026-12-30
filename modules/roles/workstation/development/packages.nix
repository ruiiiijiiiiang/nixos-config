{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.custom.roles.workstation.development.packages;
  inherit (pkgs) niri;
  systemctl = lib.getExe' pkgs.systemd "systemctl";
  mkNiriSession =
    shell:
    let
      name = "niri-${lib.toLower shell}";
      launcher = pkgs.writeShellScript "${name}-session" /* bash */ ''
        export NIRI_CONFIG="$HOME/.config/niri/config-${lib.toLower shell}.kdl"
        ${lib.getExe niri} validate || exit "$?"

        if ${systemctl} --user --quiet is-active niri.service; then
          echo "A Niri session is already running." >&2
          exit 1
        fi

        # niri-session imports these environments and leaves NIRI_CONFIG in them.
        cleanup() {
          ${systemctl} --user unset-environment NIRI_CONFIG
          ${lib.getExe' pkgs.dbus "dbus-update-activation-environment"} NIRI_CONFIG=
        }
        trap cleanup EXIT
        ${lib.getExe' niri "niri-session"}
      '';
    in
    pkgs.writeText "${name}.desktop" /* ini */ ''
      [Desktop Entry]
      Name=Niri (${shell})
      Exec=${launcher}
      Type=Application
      DesktopNames=niri
    '';

  niriWithShellSessions = pkgs.symlinkJoin {
    name = "niri-with-shell-sessions-${niri.version}";
    inherit (niri) meta version;
    paths = [ niri ];
    passthru = niri.passthru // {
      providedSessions = [
        "niri"
        "niri-mandara"
      ];
    };
    postBuild = /* bash */ ''
      # Keep the existing niri session ID for the default login entry.
      ln -sfn ${mkNiriSession "Noctalia"} "$out/share/wayland-sessions/niri.desktop"
      ln -s ${mkNiriSession "Mandara"} "$out/share/wayland-sessions/niri-mandara.desktop"
    '';
  };
in
{
  imports = [ inputs.mandara.nixosModules.default ];

  options.custom.roles.workstation.development.packages = with lib; {
    enable = mkEnableOption "Enable development packages";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      iw
      mtr
      nmap
      rsync
      p7zip

      # Desktop Environment: Niri
      wl-clipboard
      xwayland-satellite
      catppuccin-cursors.frappeLavender
      noctalia

      # Desktop Environment: KDE Plasma
      catppuccin-kde
      candy-icons
      kdePackages.kirigami
      kdePackages.plasma-pa
      kdePackages.qtdeclarative

      # TUI Apps
      broot
      cava
      dust
      dysk
      fx
      gnupg
      imagemagick
      inputs.agenix.packages.${stdenv.hostPlatform.system}.default
      inputs.calinator.packages.${stdenv.hostPlatform.system}.default
      inputs.mddog.packages.${stdenv.hostPlatform.system}.default
      inputs.pyroclear.packages.${stdenv.hostPlatform.system}.default
      inputs.rs-top.packages.${stdenv.hostPlatform.system}.default
      lazyjournal
      lazynmap
      matcha
      miller
      noxdir
      ouch
      pastel
      posting
      smassh
      spicetify-cli
      stow
      superfile
      tree
      unrar
      unzip
      wakeonlan
      xplr
      yq

      # Desktop Apps
      aerion
      easyeffects
      goofcord
      kdePackages.filelight
      kdePackages.gwenview
      kdePackages.kate
      kdePackages.kcalc
      kdePackages.kolourpaint
      kdePackages.ksystemlog
      kdePackages.okular
      kdePackages.yakuake
      kitty
      obsidian
      onlyoffice-desktopeditors
      opencloud-desktop
      protonmail-bridge-gui
      remmina
      simplenote
      telegram-desktop
      vivaldi
      vlc

      # Fun stuff
      astroterm
      cbonsai
      cmatrix
      pipes
      tty-clock

      # Nix tools
      inputs.self.packages.${stdenv.hostPlatform.system}.agenix-helper
      nix-inspect
      nix-tree

      # AI
      inputs.llm-agents.packages.${stdenv.hostPlatform.system}.antigravity-cli
      inputs.llm-agents.packages.${stdenv.hostPlatform.system}.codex
      inputs.llm-agents.packages.${stdenv.hostPlatform.system}.copilot-cli
      inputs.llm-agents.packages.${stdenv.hostPlatform.system}.copilot-language-server
      inputs.llm-agents.packages.${stdenv.hostPlatform.system}.opencode

      # Development Tools
      bash-language-server
      cmake
      distrobox
      gcc
      gdb
      gnumake
      lldb
      lua55Packages.luarocks
      markdownlint-cli2
      marksman
      nodejs
      python3
      rustup
      shellcheck
      uv
      yaml-language-server
    ];

    programs = {
      command-not-found.enable = false;
      direnv = {
        enable = true;
        nix-direnv.enable = true;
      };
      kdeconnect.enable = true;
      mandara = {
        enable = true;
        package = inputs.mandara.packages.${pkgs.stdenv.hostPlatform.system}.mandara;
        binaryCache.enable = true;
        services.enable = false;
      };
      niri = {
        enable = true;
        package = niriWithShellSessions;
        useNautilus = false;
      };
      nix-index.enable = true;
      obs-studio.enable = true;
      steam.enable = true;
    };

    # virtualisation.vmware.host.enable = true;

    fonts = {
      packages = with pkgs; [
        fira
        google-fonts
        liberation_ttf
        nerd-fonts.symbols-only
        noto-fonts
        noto-fonts-color-emoji
        noto-fonts-monochrome-emoji
      ];
      fontconfig = {
        defaultFonts = {
          sansSerif = [ "Noto Sans" ];
          serif = [
            "Liberation Serif"
            "Noto Serif"
          ];
        };
      };
    };
  };
}
