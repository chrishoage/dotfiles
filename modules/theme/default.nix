# Noctalia templates own colours: gtk.css + gtk-theme gsetting (gtk3/4), qt6ct/colors (qt),
# kdeglobals (kcolorscheme). papirus-icons template copies Papirus to ~/.local/share/icons
# on first run, recolours copy, which shadows this package; delete copy for newer Papirus.
{ config, pkgs, ... }:
{
  # Theme for noctalia's GTK hook.
  home.packages = [ pkgs.adw-gtk3 ];

  gtk = {
    enable = true;
    iconTheme = {
      package = pkgs.papirus-icon-theme;
      name = "Papirus-Dark";
    };
  };

  home.pointerCursor = {
    enable = true;
    package = pkgs.capitaine-cursors;
    name = "capitaine-cursors";
    size = 24;
    gtk.enable = true;
  };

  home.sessionVariables.QT_QPA_PLATFORMTHEME = "qt6ct";

  xdg.configFile."qt6ct/qt6ct.conf".text = ''
    [Appearance]
    color_scheme_path=${config.xdg.configHome}/qt6ct/colors/noctalia.conf
    custom_palette=true
    icon_theme=Papirus-Dark
    style=Fusion
  '';
}
