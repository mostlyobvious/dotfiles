{
  config,
  lib,
  username,
  ...
}:

{
  options.my.dotfilesDir = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/Code/dotfiles";
    description = "Absolute path to the dotfiles working copy, the target of out-of-store symlinks.";
  };

  options.my.signingKey = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/.ssh/id_ed25519.pub";
    description = "Absolute path to the SSH public key used to sign commits.";
  };

  options.my.userEmail = lib.mkOption {
    type = lib.types.str;
    default = "pawel.pacana@gmail.com";
    description = "Email address used as the git commit author.";
  };

  config = {
    home.username = username;
    home.homeDirectory = "/Users/${username}";
    home.stateVersion = "26.11";

    programs.home-manager.enable = true;

    # An empty file suppresses the login banner.
    home.file.".hushlogin".text = "";

    manual.manpages.enable = false;
  };
}
