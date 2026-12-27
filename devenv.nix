{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  # Only the unfree packages we knowingly accept, not a blanket allowUnfree.
  allowUnfreePred =
    pkg:
    builtins.elem (lib.getName pkg) [
      "claude-code"
      "berkeley-mono"
      "pragmatapro"
      "vault"
    ];

  hosts = {
    pro = import ./hosts/pro.nix;
    cm = import ./hosts/cm.nix { inherit inputs; };
  };

  mkHome = import ./lib/mk-home.nix {
    inherit (inputs) nixpkgs home-manager;
    inherit inputs allowUnfreePred;
  };

  mkDarwin = import ./lib/mk-darwin.nix {
    inherit (inputs) nix-darwin determinate;
    inherit (inputs.nixpkgs) lib;
    inherit allowUnfreePred;
  };

  rubyEnv = pkgs.bundlerEnv {
    name = "agent-hooks-ruby-env";
    gemdir = ./agent-hooks;
    ruby = pkgs.ruby_3_4;
  };

  agentGuard = pkgs.callPackage ./packages/agent-guard.nix { };
  agentWorktree = pkgs.callPackage ./packages/agent-worktree.nix { };

  tracked =
    fileset:
    lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.intersection (lib.fileset.gitTracked ./.) fileset;
    };
  nixSource = tracked (lib.fileset.fileFilter (file: file.hasExt "nix") ./.);
in
{
  packages = [
    pkgs.deadnix
    pkgs.git
    pkgs.nixd
    pkgs.nixfmt
    pkgs.shfmt
    pkgs.vale
    rubyEnv
    rubyEnv.wrappedRuby
    (pkgs.callPackage ./packages/spinel.nix { })
  ];

  # A script, not a task: tasks run without a terminal, so sudo could not
  # ask for a password.
  scripts.rebuild.exec = ''
    set -euo pipefail

    host="''${1:-$(scutil --get LocalHostName)}"
    built="$(devenv build "outputs.$host")"
    system="$(${lib.getExe pkgs.jq} -er --arg key "outputs.$host.system" '.[$key]' <<< "$built")"

    # nix-darwin manages an existing Homebrew but aborts when brew is missing.
    if ! test -x /opt/homebrew/bin/brew; then
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi

    # nix-darwin aborts on the stock file the Determinate installer writes.
    if [ -f /etc/nix/nix.custom.conf ] && [ ! -L /etc/nix/nix.custom.conf ]; then
      sudo mv /etc/nix/nix.custom.conf /etc/nix/nix.custom.conf.before-nix-darwin
    fi

    sudo -H /nix/var/nix/profiles/default/bin/nix-env -p /nix/var/nix/profiles/system --set "$system"
    sudo -H "$system/activate"

    backup="HOME_MANAGER_BACKUP_EXT=hm-bak-$(date +%Y%m%d-%H%M%S)-$$"
    while IFS=$'\t' read -r user home <&3; do
      if [ "$user" = "$(whoami)" ]; then
        env "$backup" "$home/activate"
      else
        sudo -u "$user" -H env "$backup" "$home/activate"
      fi
    done 3< <(${lib.getExe pkgs.jq} -r --arg prefix "outputs.$host.homes." \
      'to_entries[] | select(.key | startswith($prefix)) | [(.key | ltrimstr($prefix)), .value] | @tsv' <<< "$built")
  '';

  claude.code = {
    enable = true;
    hooks.check = {
      hookType = "Stop";
      command = ''input=$(cat); cd "$CLAUDE_PROJECT_DIR" || exit 1; devenv build >&2 && exit 0; jq -e .stop_hook_active <<< "$input" >/dev/null && exit 1; exit 2'';
    };
    mcpServers.devenv = {
      type = "stdio";
      command = "devenv";
      args = [ "mcp" ];
    };
  };

  tasks."agent-hooks:mutant" = {
    cwd = "agent-hooks";
    showOutput = true;
    exec = "env -u MUTANT_JOBS mutant run --since HEAD^ 'AgentHooks::ColdRead*' 'AgentHooks::Guard*' 'AgentHooks::Worktree*'";
  };

  outputs =
    lib.mapAttrs (hostName: host: {
      inherit (mkDarwin hostName host) system;
      homes = lib.mapAttrs (
        user: account:
        (mkHome {
          inherit user;
          inherit (account) modules;
          system = host.arch;
        }).activationPackage
      ) host.users;
    }) hosts
    // {
      checks = {
        nixfmt = pkgs.runCommand "nixfmt-check" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
          find ${nixSource} -name '*.nix' -print0 | xargs -0 nixfmt --check
          touch $out
        '';

        deadnix = pkgs.runCommand "deadnix-check" { nativeBuildInputs = [ pkgs.deadnix ]; } ''
          deadnix --fail ${nixSource}
          touch $out
        '';

        change-writing =
          pkgs.runCommand "change-writing-check"
            {
              nativeBuildInputs = [ pkgs.vale ];
            }
            ''
              cd ${./skills/change-writing}
              vale --no-global --config=.vale.ini test --coverage styles
              printf '%s\n' 'The guide now names the required command.' | scripts/lint >/dev/null
              if printf '%s\n' 'Let me know if you want more detail.' | scripts/lint >/dev/null; then
                echo 'expected the change-writing linter to reject a chat wrapper' >&2
                exit 1
              fi
              touch $out
            '';

        merge-request-writing =
          pkgs.runCommand "merge-request-writing-check"
            {
              nativeBuildInputs = [
                pkgs.fish
                pkgs.jq
                pkgs.ripgrep
              ];
            }
            ''
              export HOME=$TMPDIR/home
              fish ${./evals/merge-request-writing/check} ${tracked ./evals}
              touch $out
            '';

        agent-hooks =
          pkgs.runCommand "agent-hooks-check"
            {
              nativeBuildInputs = [
                pkgs.git
                pkgs.nodejs
                pkgs.shfmt
                rubyEnv
                rubyEnv.wrappedRuby
              ];
            }
            ''
              cp -R ${tracked ./agent-hooks}/agent-hooks agent-hooks
              chmod -R u+w agent-hooks
              cd agent-hooks
              export HOME=$TMPDIR/home
              export LC_ALL=C.UTF-8
              export RUBYOPT=-W0

              node --test ${./config/pi}/test/*.test.mjs
              stree check bin/* $(find lib test -type f -name '*.rb' | sort)
              ruby -Itest -Ilib -e 'Dir["test/**/*_test.rb"].sort.each { |file| require File.expand_path(file) }'
              AGENT_GUARD=${lib.getExe agentGuard} ruby -Itest -e 'Dir["test/agent_guard*_test.rb"].sort.each { |file| require File.expand_path(file) }'
              AGENT_WORKTREE=${lib.getExe agentWorktree} ruby -Itest test/agent_worktree_test.rb
              touch $out
            '';
      };
    };
}
