{
  config,
  inputs,
  lib,
  ...
}:
let
  cfg = config.custom.platforms.laptop.services;
in
{
  imports = [ inputs.framework-fingerprint-led-blink.nixosModules.default ];

  options.custom.platforms.laptop.services = with lib; {
    enable = mkEnableOption "Enable laptop services";
  };

  config = lib.mkIf cfg.enable {
    services = {
      fwupd.enable = true;

      fprintd.enable = true;

      power-profiles-daemon.enable = true;
      upower.enable = true;

      blueman.enable = true;

      pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
      };

      framework-fingerprint-led-blink.enable = true;
    };

    security.pam.services = {
      login.fprintAuth = true;
      polkit-1.fprintAuth = true;
      sudo.fprintAuth = true;
    };
  };
}
