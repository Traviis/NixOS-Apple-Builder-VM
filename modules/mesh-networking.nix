{ config, lib, ... }:
let
  cfg = config.services.nixBuilderVm.mesh;
  tailscaleEnabled = cfg.provider == "tailscale";
  netbirdEnabled = cfg.provider == "netbird";
in
{
  options.services.nixBuilderVm.mesh = {
    provider = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "tailscale"
          "netbird"
        ]
      );
      default = null;
      description = "Mesh network provider to enable.";
    };

    tailscale = {
      authKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Path to a file containing the Tailscale authentication key.";
      };
      extraUpFlags = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional arguments passed to tailscale up.";
      };
      secretService = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "sops-install-secrets.service";
        description = "Systemd service that makes the Tailscale authentication key available.";
      };
    };

    netbird = {
      setupKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Path to a file containing the NetBird setup key.";
      };
      managementUrl = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional NetBird management service URL.";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 51820;
        description = "UDP port used by the NetBird client.";
      };
      secretService = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "sops-install-secrets.service";
        description = "Systemd service that makes the NetBird setup key available.";
      };
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = !tailscaleEnabled || cfg.tailscale.authKeyFile != null;
          message = "services.nixBuilderVm.mesh.tailscale.authKeyFile is required when Tailscale is enabled";
        }
        {
          assertion = !netbirdEnabled || cfg.netbird.setupKeyFile != null;
          message = "services.nixBuilderVm.mesh.netbird.setupKeyFile is required when NetBird is enabled";
        }
      ];
    }

    (lib.mkIf tailscaleEnabled {
      services.tailscale = {
        enable = true;
        authKeyFile = cfg.tailscale.authKeyFile;
        extraUpFlags = cfg.tailscale.extraUpFlags;
        openFirewall = true;
      };
      systemd.services.tailscaled-autoconnect = lib.mkIf (cfg.tailscale.secretService != null) {
        after = [ cfg.tailscale.secretService ];
        requires = [ cfg.tailscale.secretService ];
      };
    })

    (lib.mkIf netbirdEnabled {
      services.netbird.clients.default = {
        port = cfg.netbird.port;
        login = {
          enable = true;
          setupKeyFile = cfg.netbird.setupKeyFile;
          systemdDependencies = lib.optional (cfg.netbird.secretService != null) cfg.netbird.secretService;
        };
        config = lib.optionalAttrs (cfg.netbird.managementUrl != null) {
          ManagementURL = cfg.netbird.managementUrl;
        };
      };
    })
  ];
}
