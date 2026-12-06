# Every home, incl. macOS. Identity (username, homeDirectory, stateVersion): lib mkHome.
{ inputs }:
{ pkgs, ... }:
{
  imports = [
    ../modules/link
    ../modules/shell
    ../modules/git
    (import ../modules/cli { inherit inputs; })
    ../modules/vim
    inputs.self.homeManagerModules.agents
  ];

  programs.home-manager.enable = true;

  nix = {
    package = pkgs.nix;
    settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
  };
}
