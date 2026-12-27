{
  lib,
  allAccounts ? [ ],
  ...
}:

{
  # users.users.*.shell applies only to users.knownUsers, and these accounts pre-exist.
  system.activationScripts.postActivation.text = lib.concatMapStrings (name: ''
    if [ "$(dscl . -read /Users/${name} UserShell 2>/dev/null)" != "UserShell: /run/current-system/sw/bin/fish" ]; then
      dscl . -create /Users/${name} UserShell /run/current-system/sw/bin/fish
    fi
  '') allAccounts;
}
