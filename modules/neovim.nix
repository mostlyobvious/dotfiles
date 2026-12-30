{ config, pkgs, ... }:

{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    sideloadInitLua = true;
  };

  home.packages = with pkgs; [
    lua-language-server
    tree-sitter
    typescript-language-server
    vscode-langservers-extracted
    yaml-language-server
  ];

  xdg.configFile."nvim".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/config/nvim";
}
