# Linked file by file: noctalia writes noctalia.toml here.
{ config, ... }:
{
  xdg.configFile."umbriel/config.toml".source = config.dotfiles.link "modules/umbriel/config.toml";
}
