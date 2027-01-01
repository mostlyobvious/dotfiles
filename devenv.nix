{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  hosts = {
    pro = import ./hosts/pro.nix;
    cm = import ./hosts/cm.nix { inherit inputs; };
  };

  mkHome = import ./lib/mk-home.nix { inherit inputs pkgs; };
  mkDarwin = import ./lib/mk-darwin.nix { inherit inputs pkgs; };

  rubyEnv = pkgs.bundlerEnv {
    name = "agent-hooks-ruby-env";
    gemdir = ./agent-hooks;
    ruby = pkgs.ruby_3_4;
  };

  hookTests = ''Dir["test/**/*_test.rb"].sort.each { |file| require File.expand_path(file) }'';

  # Not a task: tasks have no terminal for sudo's password prompt.
  rebuild = pkgs.writeShellApplication {
    name = "rebuild";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      host="''${1:-$(scutil --get LocalHostName)}"
      built="$(devenv build "outputs.$host")"
      system="$(jq -er --arg key "outputs.$host.system" '.[$key]' <<< "$built")"

      # nix-darwin aborts when Homebrew is missing.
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
      done 3< <(jq -r --arg prefix "outputs.$host.homes." \
        'to_entries[] | select(.key | startswith($prefix)) | [(.key | ltrimstr($prefix)), .value] | @tsv' <<< "$built")
    '';
  };

  agentGuard = pkgs.callPackage ./packages/agent-guard.nix { };
  agentWorktree = pkgs.callPackage ./packages/agent-worktree.nix { };

  tracked =
    fileset:
    lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.intersection (lib.fileset.gitTracked ./.) fileset;
    };
  writingSource = tracked (
    lib.fileset.unions [
      ./evals
      ./skills/merge-request/SKILL.md
      ./skills/change-writing/SKILL.md
      ./skills/change-writing/DIAGRAMS.md
    ]
  );
  footerSource = tracked (
    lib.fileset.unions [
      ./config/pi
      ./config/claude/plugins/statusline/hooks/usage.ts
    ]
  );
  reviewSource = tracked (
    lib.fileset.unions [
      ./skills
      ./workflows
    ]
  );
  nixSource = tracked (lib.fileset.fileFilter (file: file.hasExt "nix") ./.);
in
{
  packages = [
    pkgs.deadnix
    pkgs.git
    pkgs.nixd
    pkgs.nixfmt
    pkgs.nodejs-slim
    pkgs.shfmt
    pkgs.vale
    rebuild
    rubyEnv
    rubyEnv.wrappedRuby
    (pkgs.callPackage ./packages/spinel.nix { })
  ];

  claude.code = {
    enable = true;
    hooks.check = {
      hookType = "Stop";
      command = ''"$(git rev-parse --show-toplevel)/config/check-project"'';
    };
    mcpServers.devenv = {
      type = "stdio";
      command = "devenv";
      args = [ "mcp" ];
    };
  };

  tasks."skills:check" = {
    showOutput = true;
    exec = ''
      stale=0
      for source in "$DEVENV_ROOT"/skills/*/SKILL.md; do
        for directory in "$HOME/.claude/skills" "$HOME/.agents/skills"; do
          installed="$directory/''${source#"$DEVENV_ROOT/skills/"}"
          if ! [[ "$installed" -ef "$source" && -r "$installed" ]]; then
            echo "Missing or stale skill: $installed"
            stale=1
          fi
        done
      done
      if (( stale )); then
        echo "Run rebuild to refresh the skill links."
        exit 1
      fi
    '';
  };

  tasks."agent-hooks:mutant" = {
    cwd = "agent-hooks";
    showOutput = true;
    exec = ''
      set -e
      recording=$(mktemp -d)
      trap 'rm -rf "$recording"' EXIT
      ruby -Itest -Ilib -rsimplecov -e '
        SimpleCov.start do
          track_tests
          formats :json
          coverage_dir ARGV.shift
        end
        ${hookTests}
      ' "$recording/raw"
      # Mutant 0.17 matches generated Minitest cases by file:line, without SimpleCov's [Class#test] suffix.
      ${lib.getExe pkgs.jq} '.contexts |= map(sub("\\[.*$"; ""))' "$recording/raw/coverage.json" > "$recording/coverage.json"
      env -u MUTANT_JOBS TMPDIR="$recording" mutant run -r ./test/support/mutant_selection \
        --selection context_map --selection-path "$recording" --since HEAD^ \
        'AgentHooks::ColdRead*' 'AgentHooks::GitRepository*' 'AgentHooks::Guard*' 'AgentHooks::ShellCommand*' 'AgentHooks::Worktree*'
    '';
  };

  outputs =
    lib.mapAttrs (hostName: host: {
      inherit (mkDarwin hostName host) system;
      homes = lib.mapAttrs (
        user: account:
        (mkHome {
          inherit user;
          inherit (account) modules;
        }).activationPackage
      ) host.users;
    }) hosts
    // {
      checks = {
        codex-reviewer = (import ./packages/codex-reviewer.nix { inherit pkgs; }).check;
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
              fish --no-config ${./evals/merge-request-writing/check} ${writingSource}
              touch $out
            '';

        agent-hooks =
          pkgs.runCommand "agent-hooks-check"
            {
              nativeBuildInputs = [
                agentGuard
                agentWorktree
                pkgs.git
                (pkgs.extend inputs.llm-agents.overlays.shared-nixpkgs).llm-agents.pi
                pkgs.nodejs-slim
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

              node --test ${footerSource}/config/pi/test/*.test.mjs ${reviewSource}/workflows/test/*.test.mjs
              stree check bin/* $(find lib test -type f -name '*.rb' | sort)
              ruby -Itest -Ilib -e '${hookTests}'
              AGENT_GUARD=${lib.getExe agentGuard} ruby -Itest -e 'Dir["test/agent_guard*_test.rb"].sort.each { |file| require File.expand_path(file) }'
              AGENT_WORKTREE=${lib.getExe agentWorktree} ruby -Itest -Ilib -e 'require "agent_worktree_test"; require "cleanup_test"'
              touch $out
            '';
      };
    };
}
