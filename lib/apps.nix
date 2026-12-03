{
  nixpkgs,
  nix-darwin,
  lib,
  self,
}:

# Two commands, total: `bootstrap <host>` on a fresh machine, `switch`
# forever after. Both run the same per-host sequence — system, then every
# account's home, then every VM — derived from the host tree so a new
# account or VM needs no new app.
hosts: system:
let
  pkgs = nixpkgs.legacyPackages.${system};

  mkApp = name: text: {
    type = "app";
    program = "${
      pkgs.writeShellApplication {
        inherit name text;
        runtimeInputs = with pkgs; [
          curl
          lima
        ];
      }
    }/bin/${name}";
  };

  darwinRebuild = "${nix-darwin.packages.${system}.darwin-rebuild}/bin/darwin-rebuild";
  backupExtension = "hm-bak-$(date +%Y%m%d-%H%M%S)-$$";

  # Every account: build its home, then activate directly if we're the
  # invoking user, else via sudo -u. Not gated on admin-ness — any admin can
  # run switch, and only sudo (step 1 above) requires one.
  accountScript = hostName: accountName: ''
    RESULT="$(nix build ${self}#homeConfigurations."${hostName}-${accountName}".activationPackage --no-link --print-out-paths)"
    if [ "$WHOAMI" = "${accountName}" ]; then
      HOME_MANAGER_BACKUP_EXT="${backupExtension}" "$RESULT/activate"
    else
      sudo -u ${accountName} -H env HOME_MANAGER_BACKUP_EXT="${backupExtension}" "$RESULT/activate"
    fi
  '';

  # Every VM: start it, then rebuild its system and its guest home straight
  # from the read-only dotfiles mount (no rsync staging).
  vmScript = vmName: ''
    STATUS="$(limactl list --format '{{.Name}}	{{.Status}}' | awk -v vm="${vmName}" '$1 == vm { print $2 }')"
    if [ -z "$STATUS" ]; then
      limactl start --tty=false --name="${vmName}" "${self + "/vms/${vmName}/lima.yaml"}"
    elif [ "$STATUS" != "Running" ]; then
      limactl start "${vmName}"
    fi

    limactl shell --workdir=/tmp "${vmName}" -- sudo nixos-rebuild switch --flake /mnt/dotfiles#${vmName}

    # single-quoted on purpose: the vars and $(...) run in the guest, not here.
    # HOME comes from passwd, not the login session: nixos-rebuild above may have
    # just changed the account's home, and a session opened before that still
    # carries the old value, which home-manager refuses to activate against.
    # shellcheck disable=SC2016
    limactl shell --workdir=/tmp "${vmName}" -- bash -c '
      set -euo pipefail
      export HOME="$(getent passwd "$(id -un)" | cut -d: -f6)"
      RESULT="$(nix build /mnt/dotfiles#homeConfigurations.${vmName}.activationPackage --no-link --print-out-paths)"
      HOME_MANAGER_BACKUP_EXT="${backupExtension}" "$RESULT/activate"
    '
  '';

  hostScript = hostName: host: ''
    # nix-darwin's homebrew module only manages an existing install and
    # aborts activation when brew is missing.
    if ! test -x /opt/homebrew/bin/brew; then
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi

    sudo -H ${darwinRebuild} switch --flake ${self}#${hostName}

    WHOAMI="$(whoami)"

    ${lib.concatStrings (map (accountScript hostName) (builtins.attrNames host.users))}
    ${lib.concatStrings (map vmScript (builtins.attrNames (host.vms or { })))}
  '';

  # One case branch per known host; the caller decides how $HOST gets set.
  hostCases = lib.concatStrings (
    lib.mapAttrsToList (hostName: host: ''
      ${hostName})
      ${hostScript hostName host}
        ;;
    '') hosts
  );
in
{
  bootstrap = mkApp "dotfiles-bootstrap" ''
    HOST="''${1:?usage: bootstrap <host>}"

    # The Determinate installer writes a stock /etc/nix/nix.custom.conf.
    # nix-darwin manages that path (as a symlink, via the determinate
    # module) and aborts activation on a file it didn't write; park the
    # original under the suffix its error message asks for.
    if [ -f /etc/nix/nix.custom.conf ] && [ ! -L /etc/nix/nix.custom.conf ]; then
      sudo mv /etc/nix/nix.custom.conf /etc/nix/nix.custom.conf.before-nix-darwin
    fi

    case "$HOST" in
      ${hostCases}
      *)
        echo "Unknown host: $HOST" >&2
        exit 1
        ;;
    esac
  '';

  switch = mkApp "dotfiles-switch" ''
    HOST="$(scutil --get LocalHostName)"

    case "$HOST" in
      ${hostCases}
      *)
        echo "Unknown host: $HOST" >&2
        exit 1
        ;;
    esac
  '';
}
