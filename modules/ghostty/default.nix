{ config, ... }:
{
  # No settings, so the module leaves ghostty/config to the live link below.
  programs.ghostty = {
    enable = true;
    # The config's shell-integration = detect already injects it.
    enableFishIntegration = false;
    # Launched with session env; D-Bus-activated unit would get user manager's.
    systemd.enable = false;
  };

  xdg.configFile."ghostty/config".source = config.dotfiles.link "modules/ghostty/config";
}
