{
  networking.hostName = "input-builder";
  services.openssh.enable = true;
  services.nixBuilderVm = {
    builder = {
      enable = true;
      vaultAddress = "https://input-vault.invalid";
      roleIdFile = "/run/secrets/builder-role-id";
      secretIdFile = "/run/secrets/builder-secret-id";
      principals = [ "input-builder" ];
    };
    consul = {
      enable = true;
      vaultAddress = "https://input-vault.invalid";
      roleIdFile = "/run/secrets/consul-role-id";
      secretIdFile = "/run/secrets/consul-secret-id";
      credentialsPath = "consul/creds/input-builder";
      gossipKeyPath = "kv/data/consul/gossip-key";
      retryJoin = [ "input-consul.invalid" ];
    };
  };
}
