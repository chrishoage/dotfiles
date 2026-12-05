{ config, lib, ... }:
let
  cfg = config.dotfiles.noctalia;
  link = path: config.dotfiles.link "modules/noctalia/${path}";
in
{
  options.dotfiles.noctalia.plugins = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    default = { };
    example = lib.literalExpression ''{ "me/my-plugin" = ./my-plugin; }'';
    description = ''
      Local plugins: id -> plugin dir. Each is linked into
      ~/.local/share/noctalia/plugins/<id basename> and enabled via a generated
      plugins.toml. Merges across modules, so consumers add their own.
    '';
  };

  config = {
    dotfiles.noctalia.plugins = {
      "chris/project-launcher" = link "plugins/project-launcher";
      "chris/umbriel-layout" = link "plugins/umbriel-layout";
    };

    xdg.configFile = {
      "noctalia/config.toml".source = link "config.toml";
      # noctalia merges every *.toml here; [plugins] lives only in this file.
      "noctalia/plugins.toml".text = ''
        [plugins]
        enabled = ${builtins.toJSON (lib.attrNames cfg.plugins)}
      '';
    };

    xdg.dataFile = lib.mapAttrs' (
      id: source: lib.nameValuePair "noctalia/plugins/${baseNameOf id}" { inherit source; }
    ) cfg.plugins;
  };
}
