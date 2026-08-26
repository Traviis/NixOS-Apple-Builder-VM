{ config, lib, ... }:
let
  sshService = lib.findFirst (
    service: service.name == "ssh"
  ) null config.services.consul.extraConfig.services;
  builderService = lib.findFirst (
    service: service.name == "nix-builder-aarch64-linux"
  ) null config.services.consul.extraConfig.services;
in
{
  assertions = [
    {
      assertion = config.networking.hostName == "nix-builder-utm";
      message = "builder hostname must be nix-builder-utm";
    }
    {
      assertion = config.nixpkgs.hostPlatform.system == "aarch64-linux";
      message = "builder must target aarch64-linux";
    }
    {
      assertion = config.services.openssh.enable;
      message = "administrative SSH must be enabled";
    }
    {
      assertion = config.services.nixBuilderVm.builder.enable;
      message = "dedicated Nix builder SSH service must be enabled";
    }
    {
      assertion = config.services.nixBuilderVm.consul.enable;
      message = "Consul integration must be enabled";
    }
    {
      assertion = sshService != null && sshService.port == 22;
      message = "administrative SSH must be registered in Consul";
    }
    {
      assertion =
        builderService != null && builderService.port == config.services.nixBuilderVm.builder.port;
      message = "Nix builder SSH must be registered in Consul";
    }
    {
      assertion = config.services.nixBuilderVm.consul.roleIdFile != null;
      message = "Consul Vault AppRole role ID file must be configured";
    }
  ];
}
