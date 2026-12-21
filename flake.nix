{
  description = "Home Manager dotfiles";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # No follows: numtide's cache holds builds for its own nixpkgs.
    llm-agents.url = "github:numtide/llm-agents.nix";
    # No follows: sonora.cachix.org holds builds for its own nixpkgs. stable = latest cached release.
    sonora.url = "github:sonorahq/sonora/stable";
    # Weekly prebuilt nixpkgs file index (comma, command-not-found).
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Third-party skills plugin (homeManagerModules.agents).
    mattpocock-skills = {
      url = "github:mattpocock/skills";
      flake = false;
    };
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      inherit (import ./lib { inherit inputs; }) mkHome;
    in
    {
      # Standalone: docs in README.md.
      homeConfigurations = {
        "chris@sirius" = mkHome {
          system = "x86_64-linux";
          username = "chris";
          modules = [
            self.homeManagerModules.desktop
            self.homeManagerModules.workstation
            self.homeManagerModules.sirius
          ];
        };
        "chris@dyton" = mkHome {
          system = "x86_64-linux";
          username = "chris";
          modules = [
            self.homeManagerModules.desktop
            self.homeManagerModules.workstation
            self.homeManagerModules.dyton
          ];
        };
      };

      # For other flakes: they supply pkgs (unfree: vscode, delimitMate) and home.{username,homeDirectory,stateVersion}.
      homeManagerModules = {
        default = import ./home { inherit inputs; };
        desktop = import ./home/desktop.nix { inherit inputs; };
        # Agents settings, rules, Context7 key; not in agents (infra shares that).
        workstation = ./modules/agents/workstation.nix;
        sirius = ./hosts/sirius;
        dyton = ./hosts/dyton;
        # fish, prompt, zoxide, fzf, direnv; also in default. l/la need eza (cli).
        shell = ./modules/shell;
        # Claude Code + Codex packages, statusline, skills, subagents, mattpocock plugin, Context7
        # option. No required options; unset dotfiles.repo links the store copy.
        # In default too; key dedups when imported both ways.
        agents = {
          key = "github:chrishoage/dotfiles#agents";
          imports = [ (import ./modules/agents { inherit inputs; }) ];
        };
      };

      checks = lib.genAttrs systems (
        system:
        lib.mapAttrs' (name: cfg: lib.nameValuePair "home-${name}" cfg.activationPackage) (
          lib.filterAttrs (_: cfg: cfg.pkgs.stdenv.hostPlatform.system == system) self.homeConfigurations
        )
      );

      packages = forAllSystems (pkgs: {
        # Pinned for first switch, before the dev shell provides it.
        inherit (pkgs) nh;
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [
            pkgs.just
            pkgs.nh
            pkgs.nixd
            pkgs.nixfmt
            pkgs.nixfmt-tree
          ];
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
