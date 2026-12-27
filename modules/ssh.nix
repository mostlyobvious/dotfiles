{ config, lib, ... }:

let
  limaHost = name: ''
    Host ${name}
      HostName 127.0.0.1
      Port 22
      User mostlyobvious
      IdentityFile ~/.lima/_config/user
      StrictHostKeyChecking no
      UserKnownHostsFile /dev/null
      NoHostAuthenticationForLocalhost yes
      PreferredAuthentications publickey
      IdentitiesOnly yes
      ProxyCommand ssh -F ~/.lima/${name}/ssh.config lima-${name} -W %h:%p
  '';
in
{
  # Private hosts belong in ~/.ssh/config.local, outside this public repo.
  programs.ssh = {
    enable = true;

    # home-manager deprecated its implicit `Host *` defaults.
    enableDefaultConfig = false;

    includes = [
      "config.local"
      "config.d/lima"
    ];

    settings = {
      "*" = {
        AddKeysToAgent = "yes";
        ForwardAgent = true;
        ServerAliveInterval = 60;
        ServerAliveCountMax = 3;
        ControlMaster = "auto";
        ControlPath = "/tmp/ssh-%r@%h:%p";
        ControlPersist = "600";
        # Only reads the keychain; store each key once per account with
        # `ssh-add --apple-use-keychain ~/.ssh/id_ed25519`.
        UseKeychain = "yes";
        Compression = "no";
        HashKnownHosts = "no";
        UserKnownHostsFile = "~/.ssh/known_hosts";
      };
    };
  };

  # Lima changes forwarded ports on restart, so the proxy reads its generated config.
  home.file.".ssh/config.d/lima".text = lib.concatMapStrings limaHost config.my.limaVms;
}
