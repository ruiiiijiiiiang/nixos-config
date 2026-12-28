{
  description = "Nixos config flake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix-helper = {
      url = "github:ruiiiijiiiiang/agenix-helper";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        agenix.follows = "agenix";
      };
    };
    catppuccin = {
      url = "github:catppuccin/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dotfiles = {
      url = "github:ruiiiijiiiiang/dotfiles";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    file_clipper.url = "github:ruiiiijiiiiang/file_clipper";
    flake-parts.url = "github:hercules-ci/flake-parts";
    framework-fingerprint-led-blink = {
      url = "github:sophronesis/nix-framework-fingerprint-led-blink";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    infrastructure-memory = {
      url = "github:ruiiiijiiiiang/infrastructure-memory";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents.url = "github:numtide/llm-agents.nix";
    mandara = {
      url = "github:theHamdiz/mandara";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        rust-overlay.follows = "rust-overlay";
      };
    };
    mddog = {
      url = "github:qu8n/mddog";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-flatpak.url = "github:gmodena/nix-flatpak";
    nixos-cis-validator = {
      url = "github:ruiiiijiiiiang/nixos-cis-validator";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-vm-provisioner = {
      url = "github:ruiiiijiiiiang/nixos-vm-provisioner";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyroclear.url = "github:shreyanth-sureshkrishnaa/pyroclear";
    rs-top.url = "github:ruiiiijiiiiang/rs-top";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sdctl.url = "github:ruiiiijiiiiang/sdctl";
    calinator = {
      url = "github:smanookian/calinator";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    website.url = "github:ruiiiijiiiiang/website";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    wazuh = {
      url = "github:ruiiiijiiiiang/wazuh-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      perSystem =
        { system, ... }:
        {
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
        };

      imports = [
        ./hosts/flake-module.nix
        ./shells/flake-module.nix
        ./topology/flake-module.nix
      ];
    };
}
