{ pkgs, ... }:
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "pa-switch";
      runtimeInputs = [ pkgs.pulseaudio ];
      text = builtins.readFile ./pa-switch;
    })
  ];
}
