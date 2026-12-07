{
  config,
  consts,
  lib,
  pkgs,
  ...
}:
let
  inherit (consts) ports;
  cfg = config.custom.services.apps.tools.lan-mouse;
in
{
  options.custom.services.apps.tools.lan-mouse.enable = lib.mkEnableOption "Lan Mouse";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.lan-mouse ];

    networking.firewall.allowedUDPPorts = [ ports.lan-mouse ];

    systemd.user.services.lan-mouse = {
      description = "Lan Mouse";
      wantedBy = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      bindsTo = [ "graphical-session.target" ];

      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.lan-mouse} daemon";
        Restart = "on-failure";
      };
    };
  };
}
