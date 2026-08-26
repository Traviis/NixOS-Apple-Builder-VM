{ config, deployment, lib, ... }:
{
  assertions = [
    {
      assertion = deployment == "input";
      message = "deployment module must come from the flake input";
    }
    {
      assertion = config.networking.hostName == "input-builder";
      message = "hostname must come from the deployment input";
    }
    {
      assertion = config.services.nixBuilderVm.builder.vaultAddress == "https://input-vault.invalid";
      message = "Vault address must come from the deployment input";
    }
    {
      assertion = config.services.nixBuilderVm.consul.retryJoin == [ "input-consul.invalid" ];
      message = "Consul join targets must come from the deployment input";
    }
  ];

  nixpkgs.config.allowUnfreePredicate =
    package: builtins.elem (lib.getName package) [ "consul" "vault-bin" ];
  boot.isContainer = true;
  fileSystems."/" = lib.mkDefault {
    device = "none";
    fsType = "tmpfs";
  };
  system.stateVersion = "25.11";
}
