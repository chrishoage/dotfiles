# Graphical apps without own config here.
{ inputs }:
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    feishin
    # Substituter sonora.cachix.org: nix-cfg modules/nixos/desktop.
    inputs.sonora.packages.${pkgs.stdenv.hostPlatform.system}.default
    imv
    tidal-hifi
    trezor-suite
    # Not programs.vscode: extensions install from VS Code, ~/.vscode stays writable.
    vscode
    wl-clipboard
    wtype
  ];
}
