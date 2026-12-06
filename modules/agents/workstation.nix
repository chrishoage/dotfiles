# Workstation agents: settings, rules, Context7 key; atop homeManagerModules.agents (in default).
{ config, lib, ... }:
let
  rules = builtins.readFile ./rules.md;
  gitRules = builtins.readFile ./git.md;
  tools = ''
    # Available Tools

    - `bat` - safer sed for static reads
    - `rg` - grep replacement
    - `sd` - sed replacement
    - `fd` - find replacement
    - `ast-grep` - AST aware grep for grep and replace of code
  '';
in
{
  # Hand-managed, outside repo/store: 0600, bare key.
  agents.context7.keyFile = "${config.xdg.configHome}/context7/api-key";

  programs.claude-code = {
    # Deliberate choices only; Claude-written keys (theme, voice, editor mode,
    # onboarding flags) stay undeclared.
    settings = {
      model = "opus[1m]";
      effortLevel = "high";
      autoCompactWindow = 500000;
      autoMemoryEnabled = false;
      env.CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS = "10000";
      permissions = {
        defaultMode = "auto";
        deny = [ "Bash(op:*)" ];
      };
      enabledPlugins = {
        "frontend-design@claude-plugins-official" = true;
        "typescript-lsp@claude-plugins-official" = true;
        "clangd-lsp@claude-plugins-official" = true;
      };
      extraKnownMarketplaces.openai-codex.source = {
        source = "github";
        repo = "openai/codex-plugin-cc";
      };
    };
    # After shared.nix instructions: workstation rules + Git rules (agent machine pushes via skills).
    context = lib.mkAfter ''
      ${rules}
      ${gitRules}
      ${tools}- `LSP` tool - for TypeScript/JavaScript symbol work, prefer over `rg`:
        `goToDefinition`, `findReferences`, `hover` (types), `documentSymbol`,
        `workspaceSymbol`, call hierarchy. Load its schema with
        `ToolSearch("select:LSP")` first. Fall back to `rg` for non-symbol
        searches (strings, comments, config) and non-TS files.
    '';
  };

  programs.codex = {
    settings = {
      model = "gpt-6.1-sol";
      model_reasoning_effort = "medium";
    };
    context = lib.mkAfter ''
      ${rules}
      ${gitRules}
      ${tools}'';
  };
}
