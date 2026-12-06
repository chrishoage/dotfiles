# rclone, encrypted hand-managed config, on-demand FUSE mounts.
# Linux desktop only: systemd user units under /media/chris (NixOS desktop module).
# Driven by noctalia rclone-mounts plugin (./plugin, enabled through dotfiles.noctalia.plugins).
{ config, pkgs, ... }:
let
  # rclone splits command CSV-style: item path (has space) needs real double quotes,
  # escaped inside the double-quoted strings below.
  passwordCommand = ''op read "op://Private/rclone config/password"'';
  passwordCommandEscaped = builtins.replaceStrings [ ''"'' ] [ ''\"'' ] passwordCommand;
in
{
  # Not programs.rclone: ~/.config/rclone/rclone.conf is hand-managed (encrypted by rclone,
  # token refreshes write it); module must not own it.
  home.packages = [ pkgs.rclone ];

  # Unlocks encrypted rclone.conf via 1Password. HM writes unescaped inside `export NAME="..."`.
  home.sessionVariables.RCLONE_PASSWORD_COMMAND = passwordCommandEscaped;

  dotfiles.noctalia.plugins."chris/rclone-mounts" = config.dotfiles.link "modules/rclone/plugin";

  # `systemctl --user start rclone@<remote>` mounts at /media/chris/<remote>, GIO lists in sidebar.
  # Instance systemd-escaped; %I is remote name. File-manager unmount ends unit cleanly.
  systemd.user.services."rclone@" = {
    Unit.Description = "rclone mount of %I:";
    Service = {
      Type = "notify";
      # User units lack session vars. fusermount3 must be setuid wrapper;
      # op from 1Password NixOS module.
      Environment = [
        "PATH=/run/wrappers/bin:/run/current-system/sw/bin"
        # Quoted whole: systemd splits Environment= on unquoted spaces.
        ''"RCLONE_PASSWORD_COMMAND=${passwordCommandEscaped}"''
      ];
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p /media/chris/%I";
      ExecStart = "${pkgs.rclone}/bin/rclone mount %I: /media/chris/%I --vfs-cache-mode writes";
      ExecStop = "/run/wrappers/bin/fusermount3 -u -z /media/chris/%I";
      # No empty mount points left behind.
      ExecStopPost = "-${pkgs.coreutils}/bin/rmdir /media/chris/%I";
    };
  };
}
