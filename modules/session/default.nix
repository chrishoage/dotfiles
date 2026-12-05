{ ... }:
{
  services.udiskie = {
    enable = true;
    tray = "always";
  };

  xdg.configFile."systemd/user/gnome-keyring-daemon.service.d/override.conf".text = ''
    [Unit]
    After=graphical-session.target
  '';
}
