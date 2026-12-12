# flake.nix

{
  description = "Nixos config flake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, disko, ... }@inputs:
    let
      mkSystem = {
        hostname,
        system ? "x86_64-linux",
        extraVars ? {},
        extraModules ? [],
        withDisko ? true,
        withHardwareConfig ? true
      }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit self inputs;
            variables = (import ./variables.nix) // extraVars;
            pkgs-unstable = import inputs.nixpkgs-unstable {
              inherit system;
              config.allowUnfree = true;
            };
          };
          modules =
            nixpkgs.lib.optionals withDisko [ disko.nixosModules.disko ]
            ++ nixpkgs.lib.optionals withHardwareConfig [ ./hosts/${hostname}/hardware-configuration.nix ]
            ++ [
              ./hosts/${hostname}/configuration.nix
              ./modules/nixos
              home-manager.nixosModules.home-manager
            ]
            ++ extraModules;
        };
    in
    {
      nixosConfigurations = {
        nixos-laptop = mkSystem {
          hostname = "nixos-laptop";
          extraModules = [ inputs.nixos-hardware.nixosModules.framework-amd-ai-300-series ];
        };

        nixos-desktop = mkSystem { hostname = "nixos-desktop"; };

        nixos-rugged = mkSystem {
          hostname = "nixos-rugged";
          extraVars = { displayScale = 1; };
        };

        # Per-host displayScale overrides:
        # nixos-laptop: extraVars = { displayScale = 1.5; };
        # nixos-desktop: extraVars = { displayScale = 1; };

        nixos-vm = mkSystem {
          hostname = "nixos-vm";
          extraVars = { bootDevice = "/dev/vda"; isBIOS = true; displayScale = 1; };
        };

      };

      homeModules.default = ./modules/home-manager;

      templates.devshell = {
        path = ./templates/devshell;
        description = "Project dev shell built from this repo's rust/go/c-cpp/python-dev home-manager options";
      };
      templates.default = self.templates.devshell;
    };
}
