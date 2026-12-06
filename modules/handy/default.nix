# Handy umbriel keybind + window rule, linked as include of shared config;
# only importing homes carry them.
{ config, pkgs, ... }:
{
  # Types via wtype, or ydotool from workstation module.
  home.packages = [ pkgs.handy ];

  xdg.configFile."umbriel/handy.toml".source = config.dotfiles.link "modules/handy/umbriel.toml";
}
