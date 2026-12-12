{ config, pkgs, ... }:
{
  # Portal and FileManager1 D-Bus services ship in the package; umbriel-portals.conf picks luciole's chooser.
  home.packages = [ pkgs.luciole ];

  xdg.configFile."luciole/settings.toml".source = config.dotfiles.link "modules/luciole/settings.toml";
}
