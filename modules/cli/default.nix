# Everyday CLI for all machines, incl. future macOS. Project tools: repo dev shell;
# Linux system/hardware tools: NixOS modules.
{ inputs }:
{ pkgs, ... }:
{
  imports = [ inputs.nix-index-database.homeModules.default ];

  # `, <cmd>` runs from nixpkgs uninstalled; unknown command names providing package.
  programs.nix-index-database.comma.enable = true;
  programs.nix-index.enable = true;

  home.packages = with pkgs; [
    ripgrep
    fd
    sd
    bat
    eza
    dust
    tree
    ast-grep
    jq
    yq-go
    gh
    jujutsu
    _7zz
    unar
    unzip
    zip
    wget
    btop
    fastfetch
    glow
  ];

  programs.micro = {
    enable = true;
    settings.mkparents = true;
  };
  home.sessionVariables = {
    EDITOR = "micro";
    # -Q --no-vbell: no bell. -FR: git and gh only add their own when LESS is unset.
    LESS = "-FRQ --no-vbell";
    # systemd ignores LESS; its default is FRSXMK.
    SYSTEMD_LESS = "-FRSXMKQ --no-vbell";
  };

  # HM default starts zellij in every fish shell.
  programs.zellij = {
    enable = true;
    enableFishIntegration = false;
  };

  # No programs.btop: noctalia's btop template edits btop.conf; HM must not own it.

  programs.tealdeer.enable = true;

  home.file.".hushlogin".text = "";
}
