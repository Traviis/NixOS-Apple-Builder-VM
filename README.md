# NixOS Apple Silicon builder VM

Creates a NixOS virtual machine for Apple silicon Macs whose primary purpose is to act as a remote `aarch64-linux` builder for Nix. The VM runs under UTM using native Apple virtualization, allowing other Nix machines to offload ARM64 Linux builds to the Mac.

The VM can expose a dedicated SSH endpoint that only serves `nix-daemon --stdio`. Optional Vault integration uses AppRole authentication to obtain a Vault-signed SSH host certificate and the CA used to authenticate builder clients. Optional Consul integration obtains a dynamic ACL token and gossip key from Vault, joins a Consul datacenter, and registers the Nix builder and administrative SSH endpoints as Consul services. The VM may also join Tailscale or NetBird.

This repository owns reusable VM and service behavior. A separate deployment flake owns all environment-specific values: hostname, users, SSH keys, Vault addresses and paths, AppRole secret files, Consul join targets, service names, and mesh enrollment credentials.

## Configure through one flake input

The root flake has one deployment seam:

```nix
inputs.deployment.url = "path:./deployment";
```

For a real installation, change only that input URL:

```nix
inputs.deployment.url = "git+ssh://git@github.com/your-organization/builder-deployment.git";
```

The referenced private flake must export `nixosModules.default`:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { sops-nix, ... }: {
    nixosModules.default = { config, ... }: {
      imports = [ sops-nix.nixosModules.sops ];

      networking.hostName = "builder";
      services.openssh.enable = true;

      users.users.operator = {
        isNormalUser = true;
        extraGroups = [ "wheel" ];
        openssh.authorizedKeys.keys = [ "ssh-ed25519 YOUR_PUBLIC_KEY" ];
      };

      sops.secrets = {
        consul-role-id.sopsFile = ./secrets/builder.yaml;
        consul-secret-id.sopsFile = ./secrets/builder.yaml;
        builder-role-id.sopsFile = ./secrets/builder.yaml;
        builder-secret-id.sopsFile = ./secrets/builder.yaml;
        mesh-key.sopsFile = ./secrets/builder.yaml;
      };

      services.nixBuilderVm = {
        builder = {
          enable = true;
          vaultAddress = "https://your-vault";
          roleIdFile = config.sops.secrets.builder-role-id.path;
          secretIdFile = config.sops.secrets.builder-secret-id.path;
          principals = [ config.networking.hostName ];
          hostMount = "ssh-hosts";
          clientMount = "ssh-clients";
          hostRole = "builder-host";
        };

        consul = {
          enable = true;
          vaultAddress = "https://your-vault";
          roleIdFile = config.sops.secrets.consul-role-id.path;
          secretIdFile = config.sops.secrets.consul-secret-id.path;
          credentialsPath = "consul/creds/builder";
          gossipKeyPath = "kv/data/consul/gossip-key";
          retryJoin = [ "your-consul-server" ];
          datacenter = "dc1";
        };

        mesh = {
          provider = "tailscale";
          tailscale.authKeyFile = config.sops.secrets.mesh-key.path;
        };
      };
    };
  };
}
```

Use `provider = "netbird"` with `netbird.setupKeyFile` for NetBird, or `provider = null` to disable mesh networking.

The checked-in `deployment` input exports an empty module so the public repository evaluates without private credentials. It is not a production configuration.

## Outputs

- `nixosModules.default`: reusable Vault, Consul, builder SSH, and mesh modules.
- `nixosConfigurations.nix-builder-utm`: UTM image configuration composed with the `deployment` input.
- `packages.aarch64-linux.diskImage`: UEFI qcow2 image.
- `packages.aarch64-darwin.linuxBuilder`: user-scoped Apple Virtualization.framework helper builder.

## Verification

```bash
./scripts/verify
for script in scripts/*; do bash -n "$script"; done
```

## Build on macOS

The helper script requires an explicit SSH destination; no machine identity is embedded:

```bash
MAC_HOST=user@your-mac ./scripts/build-on-mac
```

Import the resulting qcow2 into UTM as a VirtIO drive, enable UEFI, and use Apple virtualization. Each VM clone needs a separate writable disk and a distinct deployment input configuration.
