{
  description = "NixOS aarch64 build VM for UTM";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    deployment.url = "path:./deployment";
  };

  outputs =
    {
      nixpkgs,
      deployment,
      ...
    }:
    let
      system = "aarch64-linux";
      macSystem = "aarch64-darwin";
      publicModule = {
        imports = [
          ./modules/nix-builder-host.nix
          ./modules/consul.nix
          ./modules/mesh-networking.nix
        ];
      };
      imageModules = [
        publicModule
        ./hosts/nix-builder-utm.nix
        deployment.nixosModules.default
      ];
      configuration = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = imageModules;
      };
      inputDrivenTest = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs.deployment = "input";
        modules = [
          publicModule
          ./tests/deployment/module.nix
          ./tests/input-driven.nix
        ];
      };
      meshConfiguration =
        provider: secretOption:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            publicModule
            ({ ... }: {
              services.nixBuilderVm.mesh = {
                inherit provider;
                ${provider}.${secretOption} = "/run/secrets/${provider}-key";
              };
            })
            ./tests/mesh-networking.nix
          ];
        };
    in
    {
      nixosModules.default = publicModule;
      nixosConfigurations = {
        nix-builder-utm = configuration;
        input-driven-test = inputDrivenTest;
        mesh-tailscale-test = meshConfiguration "tailscale" "authKeyFile";
        mesh-netbird-test = meshConfiguration "netbird" "setupKeyFile";
      };

      packages.${system} = {
        default = configuration.config.system.build.images.qemu-efi;
        diskImage = configuration.config.system.build.images.qemu-efi;
      };

      packages.${macSystem}.linuxBuilder =
        let
          linuxBuilder = nixpkgs.lib.nixosSystem {
            system = "aarch64-linux";
            modules = [
              "${nixpkgs}/nixos/modules/profiles/nix-builder-vz-vm.nix"
              ({ config, ... }: {
                assertions = [
                  {
                    assertion = (config.nix.settings.build-dir or null) == "/nix/.rw-store";
                    message = "builder physical build directory must use the writable data disk";
                  }
                ];

                nix.settings.build-dir = "/nix/.rw-store";

                virtualisation = {
                  host.pkgs = nixpkgs.legacyPackages.${macSystem};
                  darwin-builder = {
                    diskSize = 64 * 1024;
                    memorySize = 8 * 1024;
                    workingDirectory = "/tmp/nix-linux-builder-vz";
                  };
                };
              })
            ];
          };
        in
        linuxBuilder.config.system.build.macos-builder-installer;

      checks.${system} = {
        configuration = configuration.config.system.build.toplevel;
        input-driven = inputDrivenTest.config.system.build.toplevel;
      };

      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-tree;
      formatter.${macSystem} = nixpkgs.legacyPackages.${macSystem}.nixfmt-tree;
    };
}
