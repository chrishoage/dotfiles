# Workstation, RX 6800 XT, LG + portrait Lenovo.
{ config, pkgs, ... }:
let
  link = path: config.dotfiles.link "hosts/sirius/${path}";
in
{
  imports = [ ../../modules/handy ];

  home.packages = [
    (pkgs.writeShellApplication {
      name = "project";
      runtimeInputs = [ pkgs.jq ];
      text = builtins.readFile ./scripts/project;
    })
    pkgs.amdgpu_top
    pkgs.radeontop
    pkgs.nvtopPackages.amd
    pkgs.cameractrls-gtk4
    pkgs.video-trimmer
  ];

  xdg.configFile = {
    "umbriel/local.toml".source = link "umbriel/local.toml";

    "gamemode.ini".text = ''
      [general]
      desiredgov=performance
      desiredprof=performance
      softrealtime=on

      [cpu]
      park_cores=0-15
    '';

    # See-through over umbriel blur.
    "ghostty/host".text = ''
      background-opacity = 0.85
    '';
  };
}
