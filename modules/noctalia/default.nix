{ config, lib, ... }:
let
  cfg = config.dotfiles.noctalia;
  link = path: config.dotfiles.link "modules/noctalia/${path}";
in
{
  options.dotfiles.noctalia = {
    plugins = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      example = lib.literalExpression ''{ "me/my-plugin" = ./my-plugin; }'';
      description = ''
        Local plugins: id -> plugin dir. Each is linked into
        ~/.local/share/noctalia/plugins/<id basename> and enabled via a generated
        plugins.toml. Merges across modules, so consumers add their own.
      '';
    };
    sourcePlugins = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "noctalia/timer" ];
      description = ''
        Ids enabled from noctalia's own sources (official, community). noctalia
        fetches them at startup (not on config reload) and updates them; nothing is linked.
      '';
    };
  };

  config = {
    dotfiles.noctalia = {
      plugins."chris/project-launcher" = link "plugins/project-launcher";
      plugins."chris/flake-updates" = link "plugins/flake-updates";
      sourcePlugins = [ "noctalia/umbriel-companion" ];
    };

    xdg.configFile = {
      "noctalia/config.toml".source = link "config.toml";
      # noctalia merges every *.toml here; [plugins] lives only in this file.
      "noctalia/plugins.toml".text = ''
        [plugins]
        enabled = ${builtins.toJSON (lib.attrNames cfg.plugins ++ cfg.sourcePlugins)}
      '';
    };

    xdg.dataFile = lib.mapAttrs' (
      id: source: lib.nameValuePair "noctalia/plugins/${baseNameOf id}" { inherit source; }
    ) cfg.plugins;
  };
}
