{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.nixBuilderVm.builder;
  runDirectory = "/run/nix-builder";
  hostCertificate = "${runDirectory}/host-cert.pub";
  clientCa = "${runDirectory}/client-ca.pub";
  hostPublicKey = "${cfg.hostKey}.pub";
  principals = lib.concatStringsSep "," cfg.principals;
  sshdUnit = "sshd-nix-builder";

  vaultAgentConfig = pkgs.writeText "nix-builder-vault-agent.hcl" ''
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
      destination = "${clientCa}"
      perms       = "0444"
      command     = "${pkgs.systemd}/bin/systemctl reload-or-restart --no-block ${sshdUnit}.service"
      contents    = <<-EOT
    {{ with secret "${cfg.clientMount}/config/ca" }}{{ .Data.public_key }}{{ end }}
      EOT
    }

    template {
      destination = "${hostCertificate}"
      perms       = "0444"
      command     = "${pkgs.systemd}/bin/systemctl reload-or-restart --no-block ${sshdUnit}.service"
      contents    = <<-EOT
    {{ with secret "${cfg.hostMount}/sign/${cfg.hostRole}" (printf "public_key=%s" (trimSpace (file "${hostPublicKey}"))) "cert_type=host" (printf "valid_principals=%s" "${principals}") }}{{ .Data.signed_key }}{{ end }}
      EOT
    }
  '';

  sshdConfig = pkgs.writeText "nix-builder-sshd-config" ''
    Port ${toString cfg.port}
    HostKey ${cfg.hostKey}
    HostCertificate ${hostCertificate}
    TrustedUserCAKeys ${clientCa}

    AuthorizedKeysFile none
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    PermitRootLogin no
    PermitTTY no
    AllowAgentForwarding no
    AllowTcpForwarding no
    X11Forwarding no
    AllowUsers ${cfg.user}
    PidFile ${runDirectory}/sshd.pid

    Match User ${cfg.user}
      ForceCommand ${config.nix.package}/bin/nix-daemon --stdio
  '';
in
{
  options.services.nixBuilderVm.builder = {
    enable = lib.mkEnableOption "Vault-authenticated Nix remote builder";

    vaultAddress = lib.mkOption {
      type = lib.types.str;
      description = "Vault address used by the builder vault-agent.";
    };

    hostMount = lib.mkOption {
      type = lib.types.str;
      default = "ssh-nix-host";
      description = "Vault SSH mount that signs builder host keys.";
    };

    clientMount = lib.mkOption {
      type = lib.types.str;
      default = "ssh-nix-client";
      description = "Vault SSH mount whose CA signs builder clients.";
    };

    hostRole = lib.mkOption {
      type = lib.types.str;
      default = "nix-builder-host-${config.networking.hostName}";
      description = "Vault role that signs this builder's host key.";
    };

    roleIdFile = lib.mkOption {
      type = lib.types.str;
      description = "Path to the Vault AppRole role ID.";
    };

    secretIdFile = lib.mkOption {
      type = lib.types.str;
      description = "Path to the Vault AppRole secret ID.";
    };

    hostKey = lib.mkOption {
      type = lib.types.str;
      default = "/etc/ssh/ssh_host_ed25519_key";
      description = "SSH host key whose public key Vault signs.";
    };

    principals = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Names accepted for this builder's SSH host certificate.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "nix-builder";
      description = "Account serving nix-daemon over SSH.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 2222;
      description = "Dedicated Nix builder SSH port.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.openssh.enable;
        message = "services.nixBuilderVm.builder requires services.openssh.enable";
      }
    ];

    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.user;
      shell = pkgs.bashInteractive;
      hashedPassword = "";
      description = "Nix remote build account";
    };
    users.groups.${cfg.user} = { };

    nix.settings.trusted-users = [ cfg.user ];
    networking.firewall.allowedTCPPorts = [ cfg.port ];

    systemd.services.nix-builder-vault-agent = {
      description = "Vault agent for Nix builder SSH credentials";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      environment.HOME = "/root";
      serviceConfig = {
        ExecStart = "${pkgs.vault-bin}/bin/vault agent -config=${vaultAgentConfig}";
        Restart = "on-failure";
        RestartSec = 5;
        RuntimeDirectory = "nix-builder";
        RuntimeDirectoryPreserve = true;
      };
      unitConfig.StartLimitIntervalSec = 0;
    };

    systemd.services.nix-builder-vault-agent-ready = {
      description = "Wait for Nix builder SSH credentials";
      after = [ "nix-builder-vault-agent.service" ];
      requires = [ "nix-builder-vault-agent.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.bash}/bin/bash -c 'until test -s ${hostCertificate} -a -s ${clientCa}; do sleep 1; done'";
      };
    };

    systemd.services.${sshdUnit} = {
      description = "SSH service for Nix remote builds";
      after = [ "nix-builder-vault-agent-ready.service" ];
      requires = [ "nix-builder-vault-agent-ready.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.openssh}/bin/sshd -D -f ${sshdConfig}";
        ExecReload = "${pkgs.coreutils}/bin/kill -HUP $MAINPID";
        Restart = "on-failure";
        RestartSec = 2;
        KillMode = "process";
      };
    };
  };
}
