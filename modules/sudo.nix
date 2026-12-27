{ username, ... }:

{
  security.sudo.extraConfig = ''
    Defaults:${username} timestamp_timeout=30
  '';

  security.pam.services.sudo_local.touchIdAuth = true;
}
