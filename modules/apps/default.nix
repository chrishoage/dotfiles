# Graphical apps without own config here.
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    feishin
    imv
    nemo
    tidal-hifi
    # Not programs.vscode: extensions install from VS Code, ~/.vscode stays writable.
    vscode
    wl-clipboard
    wtype
  ];
}
