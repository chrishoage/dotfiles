# Linux homes with a graphical session; not the work laptop.
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    forgejo-cli
    # Network
    nmap
    mtr
    dig
    whois
    iperf3
    # Media
    ffmpeg
    exiftool
  ];

  imports = [
    ../modules/umbriel
    ../modules/noctalia
    ../modules/ghostty
    ../modules/mpv
    ../modules/theme
    ../modules/xdg
    ../modules/session
    ../modules/scripts
    ../modules/firefox
    ../modules/apps
    ../modules/rclone
    ../modules/luciole
  ];

  # Empty-password Enter runs PAM, so howdy (sirius) or fprintd (dyton) unlocks.
  xdg.configFile."noctalia/lockscreen.toml".text = ''
    [lockscreen]
    allow_empty_password = true
  '';
}
