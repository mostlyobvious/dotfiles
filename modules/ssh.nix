{ ... }:

{
  # Private hosts belong in ~/.ssh/config.local, outside this public repo.
  programs.ssh = {
    enable = true;

    # home-manager deprecated its implicit `Host *` defaults.
    enableDefaultConfig = false;

    includes = [ "config.local" ];

    settings = {
      "*" = {
        AddKeysToAgent = "yes";
        ServerAliveInterval = 60;
        ControlMaster = "auto";
        ControlPath = "/tmp/ssh-%r@%h:%p";
        ControlPersist = "600";
        # Only reads the keychain; store each key once per account with
        # `ssh-add --apple-use-keychain ~/.ssh/id_ed25519`.
        UseKeychain = "yes";
      };
    };
  };
}
