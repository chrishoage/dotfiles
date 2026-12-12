{ config, pkgs, ... }:
{
  # Portal and FileManager1 D-Bus services ship in the package; umbriel-portals.conf picks luciole's chooser.
  home.packages = [ pkgs.luciole ];

  xdg.configFile."luciole/settings.toml".source =
    config.dotfiles.link "modules/luciole/settings.toml";

  # Desktop-specific list: outranks mimeapps.list, which apps rewrite at runtime.
  xdg.configFile."umbriel-mimeapps.list".text = ''
    [Default Applications]
    inode/directory=dev.noctalia.luciole.desktop
  '';
}
