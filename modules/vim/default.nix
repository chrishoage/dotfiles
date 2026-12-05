{ pkgs, ... }:
{
  programs.vim = {
    enable = true;
    plugins = with pkgs.vimPlugins; [
      vim-sensible
      vim-fugitive
      vim-gitgutter
      vim-javascript-syntax
      vim-javascript
      vim-jsx-pretty
      colorizer
      vim-indent-guides
      delimitMate
      vim-airline
    ];
    extraConfig = builtins.readFile ./vimrc;
  };
}
