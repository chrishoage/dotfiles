# Every home, incl. macOS. Consumer sets home.username, home.homeDirectory, home.stateVersion.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.dotfiles = {
    repo = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Absolute path of a checkout of this repo. When set, config files link
        into it with mkOutOfStoreSymlink, so edits apply without a switch;
        otherwise they link the flake's store copy.
      '';
    };
    link = lib.mkOption {
      type = lib.types.functionTo lib.types.raw;
      readOnly = true;
      internal = true;
      description = "Repo-relative path -> home file source: live checkout or store copy.";
    };
  };

  imports = [
    ../modules/shell
    ../modules/git
    (import ../modules/cli { inherit inputs; })
    ../modules/vim
    inputs.self.homeManagerModules.agents
  ];

  config = {
    dotfiles.link =
      rel:
      if config.dotfiles.repo == null then
        ../. + "/${rel}"
      else
        config.lib.file.mkOutOfStoreSymlink "${config.dotfiles.repo}/${rel}";

    programs.home-manager.enable = true;

    nix = {
      package = pkgs.nix;
      settings.experimental-features = [
        "nix-command"
        "flakes"
      ];
    };
  };
}
