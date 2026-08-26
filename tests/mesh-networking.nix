{ config, lib, ... }:
let
  cfg = config.services.nixBuilderVm.mesh;
in
{
  assertions = [
    {
      assertion = cfg.provider != null;
      message = "mesh test must select a provider";
    }
    {
      assertion =
        if cfg.provider == "tailscale" then
          config.services.tailscale.enable
          && config.services.tailscale.authKeyFile == cfg.tailscale.authKeyFile
        else
          config.services.netbird.clients.default.login.enable
          && config.services.netbird.clients.default.login.setupKeyFile == cfg.netbird.setupKeyFile;
      message = "selected mesh provider must receive its secret file";
    }
    {
      assertion = !(config.services.tailscale.enable && config.services.netbird.clients != { });
      message = "only one mesh provider may be enabled";
    }
    {
      assertion =
        if cfg.provider == "tailscale" then
          builtins.elem "sops-install-secrets.service" config.systemd.services.tailscaled-autoconnect.after
        else
          builtins.elem "sops-install-secrets.service" config.systemd.services."netbird-default-login".after;
      message = "mesh login must wait for SOPS secrets";
    }
  ];

  boot.isContainer = true;
  fileSystems."/" = lib.mkDefault {
    device = "none";
    fsType = "tmpfs";
  };
  system.stateVersion = "25.11";
}
