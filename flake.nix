{
  description = "Home Manager dotfiles";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # No follows: numtide's cache holds builds for its own nixpkgs.
    llm-agents.url = "github:numtide/llm-agents.nix";
    # Weekly prebuilt nixpkgs file index (comma, command-not-found).
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, ... }@inputs:
    let
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs [
          "x86_64-linux"
          "aarch64-darwin"
        ] (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # Consumer supplies pkgs (unfree: vscode, delimitMate) and home.{username,homeDirectory,stateVersion}.
      homeManagerModules = {
        default = import ./home { inherit inputs; };
        desktop = ./home/desktop.nix;
        sirius = ./hosts/sirius;
        dyton = ./hosts/dyton;
        # fish, prompt, zoxide, fzf, direnv; also in default. l/la need eza (cli).
        shell = ./modules/shell;
        # In default too; key dedups when imported both ways.
        agents = {
          key = "github:chrishoage/dotfiles#agents";
          imports = [ (import ./modules/agents { inherit inputs; }) ];
        };
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [
            pkgs.nixd
            pkgs.nixfmt
            pkgs.nixfmt-tree
          ];
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
