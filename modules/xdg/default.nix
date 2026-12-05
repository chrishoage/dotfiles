{ config, ... }:
{
  xdg.userDirs = {
    enable = true;
    createDirectories = false;
    projects = "${config.home.homeDirectory}/projects";
  };

  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "com.mitchellh.ghostty.desktop" ];
  };
}
