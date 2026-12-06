# Home builder: pkgs with the unfree allowlist, overlay, identity, default module.
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;
  unfree = import ./unfree.nix;
in
{
  mkHome =
    {
      system,
      username,
      homeDirectory ? "${if lib.hasSuffix "-darwin" system then "/Users" else "/home"}/${username}",
      stateVersion ? "26.11",
      # Live-edit target for dotfiles.link; null links the store copy.
      checkout ? "${homeDirectory}/projects/github/chrishoage/dotfiles",
      modules ? [ ],
    }:
    inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = import inputs.nixpkgs {
        inherit system;
        config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfree;
        overlays = [ (import ./overlay.nix) ];
      };
      modules = [
        inputs.self.homeManagerModules.default
        {
          home = { inherit username homeDirectory stateVersion; };
          dotfiles.repo = lib.mkDefault checkout;
        }
      ]
      ++ modules;
    };
}
