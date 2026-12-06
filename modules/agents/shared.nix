# Skills, subagents, plugins, Context7; part of homeManagerModules.agents (default.nix) atop
# base.nix. No specialArgs; nothing desktop-specific.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.agents;
  claudeDir = config.programs.claude-code.configDir;

  # Skills: each under ./skills, plus group dirs as <group>__<skill>.
  # Listed from the store copy: pure eval cannot read dirs outside store;
  # new skill needs a switch. Third-party: agents.plugins.
  skillsDir = ./skills;
  agentsDir = ./subagents;
  dirs = dir: lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));
  isSkill = dir: builtins.pathExists (dir + "/SKILL.md");
  # Skill name -> path under modules/agents.
  skills = lib.listToAttrs (
    lib.concatMap (
      name:
      if isSkill (skillsDir + "/${name}") then
        [ (lib.nameValuePair name "skills/${name}") ]
      else
        map (skill: lib.nameValuePair "${name}__${skill}" "skills/${name}/${skill}") (
          lib.filter (skill: isSkill (skillsDir + "/${name}/${skill}")) (dirs (skillsDir + "/${name}"))
        )
    ) (dirs skillsDir)
  );
  agents = lib.attrNames (
    lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".md" name) (
      builtins.readDir agentsDir
    )
  );

  # One dir link per skill, one file link per subagent; not programs.claude-code.skills
  # (per-file links cannot follow live checkout).
  link = rel: config.dotfiles.link "modules/agents/${rel}";

  # HM names Codex plugins from pname; bare input -> "<hash>-source".
  codexPlugin =
    name: src:
    let
      manifest = "${src}/.claude-plugin/plugin.json";
      version =
        if builtins.pathExists manifest then (lib.importJSON manifest).version or "0.0.0" else "0.0.0";
    in
    pkgs.runCommandLocal "${name}-${version}" {
      pname = name;
      inherit version;
    } "cp -r ${src} $out";

  context7 = "https://mcp.context7.com/mcp";
  # Both CLIs run on each connection: key never in config file or store.
  context7Headers = pkgs.writeShellScript "context7-headers" ''
    exec ${pkgs.jq}/bin/jq -cn --rawfile key ${lib.escapeShellArg cfg.context7.keyFile} \
      '{CONTEXT7_API_KEY: ($key | rtrimstr("\n"))}'
  '';
in
{
  imports = [ ../link ];

  options.agents = {
    plugins = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      example = lib.literalExpression "{ mattpocock-skills = inputs.mattpocock-skills; }";
      description = ''
        Plugin repos, as `flake = false` inputs, to install for both CLIs,
        keyed by the name in the repo's .claude-plugin/plugin.json. Their
        skills are namespaced by it, as `<name>:<skill>`, so they can't
        collide with ours. Claude Code loads each from
        ~/.claude/skills/<name>; Codex from a copy in its plugin cache.
      '';
    };
    context7.keyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "File holding the Context7 API key, read at runtime. Unset leaves Context7 out.";
    };
  };

  config = lib.mkMerge [
    {
      programs.claude-code.context = lib.mkBefore (builtins.readFile ./instructions.md);

      programs.codex = {
        context = lib.mkBefore (builtins.readFile ./instructions.md);
        plugins = lib.mapAttrsToList codexPlugin cfg.plugins;
      };

      # Claude Code: ~/.claude/skills; Codex: ~/.agents/skills ($CODEX_HOME/skills deprecated).
      home.file = lib.mkMerge [
        (lib.mapAttrs' (
          name: rel: lib.nameValuePair "${claudeDir}/skills/${name}" { source = link rel; }
        ) skills)
        (lib.mapAttrs' (
          name: rel: lib.nameValuePair ".agents/skills/${name}" { source = link rel; }
        ) skills)
        # Codex has no subagent files.
        (lib.listToAttrs (
          map (
            file: lib.nameValuePair "${claudeDir}/agents/${file}" { source = link "subagents/${file}"; }
          ) agents
        ))
        # Whole-dir link, not programs.claude-code.plugins: nix-community/home-manager#9906
        (lib.mapAttrs' (
          name: src: lib.nameValuePair "${claudeDir}/skills/${name}" { source = src; }
        ) cfg.plugins)
      ];

      # Codex 0.172 ignores symlinked cache entries; copy.
      # HM cleanCodexPluginCache clears it next switch.
      home.activation.codexPluginCopies = lib.mkIf (cfg.plugins != { }) (
        lib.hm.dag.entryAfter [ "linkGeneration" ] (
          lib.concatMapStrings (path: ''
            path="$HOME"/${lib.escapeShellArg (lib.removePrefix "${config.home.homeDirectory}/" path)}
            if [ -L "$path" ]; then
              target=$(readlink -f "$path")
              run rm "$path"
              run cp -rL "$target" "$path"
              run chmod -R u+w "$path"
            fi
          '') (lib.filter (lib.hasInfix "/plugins/cache/home-manager/") (lib.attrNames config.home.file))
        )
      );
    }

    (lib.mkIf (cfg.context7.keyFile != null) {
      programs.claude-code.mcpServers.context7 = {
        type = "http";
        url = context7;
        headersHelper = "${context7Headers}";
      };
      programs.codex.settings.mcp_servers.context7 = {
        url = context7;
        http_headers_helper = "${context7Headers}";
      };
    })
  ];
}
