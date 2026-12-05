# X1 Carbon laptop.
{ config, ... }:
{
  xdg.configFile."umbriel/local.toml".source = config.dotfiles.link "hosts/dyton/umbriel/local.toml";
}
