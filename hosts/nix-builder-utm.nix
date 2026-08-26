{
  lib,
  modulesPath,
  pkgs,
  ...
}:
{
  imports = [ "${modulesPath}/profiles/headless.nix" ];

  networking = {
    hostName = lib.mkDefault "nix-builder";
    useDHCP = lib.mkDefault true;
    firewall.enable = true;
  };

  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = false;
    growPartition = true;
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    autoResize = true;
  };

  nixpkgs = {
    hostPlatform = "aarch64-linux";
    config.allowUnfreePredicate =
      package:
      builtins.elem (lib.getName package) [
        "consul"
        "vault-bin"
      ];
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    max-jobs = "auto";
  };

  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
    PermitRootLogin = "no";
  };

  environment.systemPackages = with pkgs; [
    btop
    curl
    git
    jq
    neovim
    ripgrep
    vault-bin
  ];

  system.stateVersion = "25.11";
}
