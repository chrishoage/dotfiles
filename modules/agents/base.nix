# Claude Code + Codex base: packages, statusline.
{ inputs }:
{ lib, pkgs, ... }:
let
  llmAgents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};

  # Script only: upstream installer also rewrites user settings.
  statusline = pkgs.writeShellScript "claude-statusline" ''
    export PATH=${
      lib.makeBinPath (
        with pkgs;
        [
          coreutils
          gnused
          gawk
          jq
          git
          ncurses
        ]
      )
    }
    exec ${pkgs.bash}/bin/bash ${./statusline.sh}
  '';
in
{
  # Mutable: CLIs write own keys; activation merges ours over.
  # Declared array replaces file's; removed key stays.
  programs.claude-code = {
    enable = true;
    # Bump llm-agents input to update; packages disable self-update.
    package = lib.mkDefault llmAgents.claude-code;
    mutableSettings = true;
    settings.statusLine = {
      type = "command";
      command = "${statusline}";
      padding = 0;
      refreshInterval = 10;
    };
  };

  programs.codex = {
    enable = true;
    package = lib.mkDefault llmAgents.codex;
    mutableSettings = true;
    # Updates come with package.
    settings.check_for_update_on_startup = false;
  };

  # Codex warns without bwrap on PATH; ignores its bundled copy.
  home.packages = lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.bubblewrap ];
}
