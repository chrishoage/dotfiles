{ pkgs, ... }:
{
  programs.fish = {
    enable = true;

    plugins = [
      {
        name = "bd";
        src = pkgs.fetchFromGitHub {
          owner = "0rax";
          repo = "fish-bd";
          rev = "ab686e028bfe95fa561a4f4e57840e36902d4d7d";
          hash = "sha256-GeWjoakXa0t2TsMC/wpLEmsSVGhHFhBVK3v9eyQdzv0=";
        };
      }
    ];

    functions = {
      g = {
        wraps = "git";
        description = "alias g git";
        body = "git $argv";
      };
      l = {
        wraps = "eza -l";
        description = "alias l eza -l";
        body = "eza -l $argv";
      };
      la = {
        wraps = "eza -la";
        description = "alias la eza -la";
        body = "eza -la $argv";
      };
    };

    interactiveShellInit = ''
      set --global fish_key_bindings fish_default_key_bindings

      if not command -q docker; and command -q podman
          function docker --wraps=podman --description 'alias docker podman'
              podman $argv
          end
      end
    '';
  };

  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.local/npm/bin"
  ];

  home.sessionVariables.GOBIN = "$HOME/.local/bin";

  programs.starship.enable = true;
  programs.zoxide.enable = true;
  programs.fzf.enable = true;
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };
}
