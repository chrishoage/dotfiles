# dotfiles.repo + dotfiles.link; imported wherever a module links repo files, dedups by path.
{ config, lib, ... }:
{
  options.dotfiles = {
    repo = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Absolute path of a checkout of this repo. When set, files link into it
        with mkOutOfStoreSymlink, so edits apply without a switch; otherwise
        they link the flake's store copy.
      '';
    };
    link = lib.mkOption {
      type = lib.types.functionTo lib.types.raw;
      readOnly = true;
      internal = true;
      description = "Repo-relative path -> home file source: live checkout or store copy.";
    };
  };

  config.dotfiles.link =
    rel:
    if config.dotfiles.repo == null then
      ../.. + "/${rel}"
    else
      config.lib.file.mkOutOfStoreSymlink "${config.dotfiles.repo}/${rel}";
}
