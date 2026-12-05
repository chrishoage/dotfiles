{ config, pkgs, ... }:
{
  home.packages = [ pkgs.mpv ];

  xdg.configFile."mpv/config".source = config.dotfiles.link "modules/mpv/config";
}
