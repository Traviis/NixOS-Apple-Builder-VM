{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.nixBuilderVm.consul;
  builderCfg = config.services.nixBuilderVm.builder;
  runDirectory = "/run/consul-vault";
  agentTokenFile = "${runDirectory}/agent-token.hcl";
  gossipKeyFile = "${runDirectory}/gossip-key.hcl";

  vaultAgentConfig = pkgs.writeText "consul-vault-agent.hcl" ''
    pid_file = "${runDirectory}/agent.pid"

    auto_auth {
      method "approle" {
        config = {
          role_id_file_path                   = "${cfg.roleIdFile}"
          secret_id_file_path                 = "${cfg.secretIdFile}"
          remove_secret_id_file_after_reading = false
        }
      }
    }

    vault {
      address = "${cfg.vaultAddress}"
    }

    template {
      destination = "${agentTokenFile}"
      perms       = "0640"
      group       = "consul"
      command     = "${pkgs.systemd}/bin/systemctl restart --no-block consul.service"
      contents    = <<-EOT
    {{ with secret "${cfg.credentialsPath}" }}
    acl {
      tokens {
        agent   = "{{ .Data.token }}"
        default = "{{ .Data.token }}"
      }
    }
    {{ end }}
      EOT
    }

    template {
      destination = "${gossipKeyFile}"
      perms       = "0640"
      group       = "consul"
      command     = "${pkgs.systemd}/bin/systemctl restart --no-block consul.service"
      contents    = <<-EOT
    {{ with secret "${cfg.gossipKeyPath}" }}
    encrypt = "{{ .Data.data.value }}"
    {{ end }}
      EOT
    }
  '';

  adminSshService = lib.optional cfg.registerAdminSsh {
    name = cfg.adminSshServiceName;
    port = cfg.adminSshPort;
    tags = [
      "nixos"
      "admin"
    ];
    checks = [
      {
        name = "SSH TCP";
        tcp = "127.0.0.1:${toString cfg.adminSshPort}";
        interval = "10s";
        timeout = "2s";
      }
    ];
  };

  builderService = lib.optional builderCfg.enable {
    name = cfg.builderServiceName;
    port = builderCfg.port;
    tags = [
      "nixos"
      "aarch64-linux"
      "big-parallel"
      "kvm"
    ];
    checks = [
      {
        name = "Nix builder SSH TCP";
        tcp = "127.0.0.1:${toString builderCfg.port}";
        interval = "10s";
        timeout = "2s";
      }
    ];
  };
in
{
  options.services.nixBuilderVm.consul = {
    enable = lib.mkEnableOption "Consul client with Vault-issued credentials";

    vaultAddress = lib.mkOption {
      type = lib.types.str;
      description = "Vault address used to obtain Consul credentials.";
    };

    roleIdFile = lib.mkOption {
      type = lib.types.str;
      description = "Path to the Vault AppRole role ID file.";
    };

    secretIdFile = lib.mkOption {
      type = lib.types.str;
      description = "Path to the Vault AppRole secret ID file.";
    };

    credentialsPath = lib.mkOption {
      type = lib.types.str;
      description = "Vault Consul secrets-engine path for the agent token.";
    };

    gossipKeyPath = lib.mkOption {
      type = lib.types.str;
      description = "Vault KV path containing the Consul gossip key.";
    };

    datacenter = lib.mkOption {
      type = lib.types.str;
      default = "dc1";
      description = "Consul datacenter.";
    };

    retryJoin = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Consul servers to join.";
    };

    registerAdminSsh = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Register the administrative SSH service in Consul.";
    };

    adminSshServiceName = lib.mkOption {
      type = lib.types.str;
      default = "ssh";
      description = "Consul service name for administrative SSH.";
    };

    adminSshPort = lib.mkOption {
      type = lib.types.port;
      default = 22;
      description = "Administrative SSH port registered in Consul.";
    };

    builderServiceName = lib.mkOption {
      type = lib.types.str;
      default = "nix-builder-aarch64-linux";
      description = "Consul service name for the Nix builder.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.consul.extraGroups = [ "keys" ];

    services.consul = {
      enable = true;
      webUi = false;
      extraConfig = {
        server = false;
        datacenter = cfg.datacenter;
        retry_join = cfg.retryJoin;
        acl = {
          enabled = true;
          default_policy = "deny";
          enable_token_persistence = true;
        };
        services = adminSshService ++ builderService;
      };
      extraConfigFiles = [
        agentTokenFile
        gossipKeyFile
      ];
    };

    systemd.services.consul-vault-agent = {
      description = "Vault agent for Consul credentials";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      environment.HOME = "/root";
      serviceConfig = {
        ExecStart = "${pkgs.vault-bin}/bin/vault agent -config=${vaultAgentConfig}";
        Restart = "on-failure";
        RestartSec = 5;
        RuntimeDirectory = "consul-vault";
        RuntimeDirectoryPreserve = true;
      };
      unitConfig.StartLimitIntervalSec = 0;
    };

    systemd.services.consul-vault-agent-ready = {
      description = "Wait for Consul credentials";
      after = [ "consul-vault-agent.service" ];
      requires = [ "consul-vault-agent.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.bash}/bin/bash -c 'until test -s ${agentTokenFile} -a -s ${gossipKeyFile}; do sleep 1; done'";
      };
    };

    systemd.services.consul = {
      after = [ "consul-vault-agent-ready.service" ];
      requires = [ "consul-vault-agent-ready.service" ];
    };
  };
}
