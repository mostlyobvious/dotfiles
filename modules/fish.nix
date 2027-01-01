{
  lib,
  pkgs,
  ...
}:

let
  agentWorktree = pkgs.callPackage ../packages/agent-worktree.nix { };
in
{
  programs.fish = {
    enable = true;
    shellAliases.less = "less -R";

    functions.commit = ''
      set -l changes (git status --porcelain --untracked-files=no); or return
      if not set -q changes[1]
          echo "Nothing to commit; stage new files first." >&2
          return 1
      end

      set -l before (git rev-parse --verify --quiet HEAD)
      pi --print --no-session -- "Create one local commit in this checkout. Use the commit and change-writing skills. If the index has staged changes, commit only those. Otherwise stage tracked changes only if they form one coherent commit; leave untracked files alone. Inspect the diff and recent history to explain the change without guessing at intent. Do not edit project files, amend or push. If the changes do not form one commit, leave them as they are and explain why. Report the resulting hash and subject."; or return

      set -l after (git rev-parse --verify --quiet HEAD); or return
      if test "$before" = "$after"
          echo "No commit created." >&2
          return 1
      end
    '';

    functions.no_sleep_more_science = ''
      caffeinate -dimsu -t 3600
    '';

    functions.wt = ''
      set -l entries (${lib.getExe agentWorktree} list); or return
      if not set -q entries[1]
          echo "No worktrees or checkouts in $HOME/Code" >&2
          return 1
      end

      set -l selected (printf "%s\n" $entries | fzf --no-sort --delimiter / --with-nth -2..); or return
      cd "$selected"; or return

      if functions --query _devenv_hook
          _devenv_hook
      end
    '';

    functions.wtc = ''
      if test (count $argv) -ne 1
          echo "Usage: wtc <branch>" >&2
          return 2
      end

      set -l dest (${lib.getExe agentWorktree} create $argv); or return
      cd "$dest"
    '';

    functions.__wt_cleanup = ''
      set -l previous "$PWD"
      if not contains -- --dry-run $argv; and string match -q -- "$HOME/Code/worktrees/*/*" (pwd -P)
          set -l main (${lib.getExe agentWorktree} list)[1]
          if test -n "$main"; and not string match -q -- "$HOME/Code/worktrees/*" "$main"
              cd "$main"; or return
          end
      end

      ${lib.getExe agentWorktree} $argv
      set -l result $status
      if test -d "$previous"; and test "$PWD" != "$previous"
          cd "$previous"; or return
      end
      return $result
    '';

    functions.__wtd = ''
      set -l command $argv[1]
      if test (count $argv) -gt 2
          echo "Usage: $command [repo/worktree]" >&2
          return 2
      end
      set -l selected $argv[2]
      if test -z "$selected"
          set selected (
              ${lib.getExe agentWorktree} list \
                  | string match -- "$HOME/Code/worktrees/*" \
                  | fzf --delimiter / --with-nth -2.. \
                      --preview "git -C {} status --short --branch; echo; git -C {} diff --stat HEAD"
          ); or return
      end

      set -l flags
      if test "$command" = wtf
          set flags --force
      end
      __wt_cleanup remove $flags "$selected"
    '';

    functions.ae = ''
      if test (count $argv) -gt 1
          echo "Usage: ae [directory]" >&2
          return 2
      end

      set -l targets (${lib.getExe agentWorktree} targets $argv); or return

      if test (count $targets) -eq 0
          echo "No active agent worktree; pass a directory" >&2
          return 1
      end

      set -l target $targets[1]
      if test (count $targets) -gt 1
          set target (printf "%s\n" $targets | fzf --no-sort --delimiter \t --with-nth 2..); or return
      end

      set -l fields (string split \t -- $target)
      set -l socket $fields[1]
      if nvim --server $socket --remote-expr 1 >/dev/null 2>&1
          nvim --server $socket --remote-ui
          return
      end

      rm -f $socket
      mkdir -p (path dirname $socket)

      set -l review
      if test -n "$fields[3]"
          set review -c "lua require('agent_review').update('$fields[3]')"
      end

      if test -f $fields[2]/devenv.nix
          env -C $fields[2] devenv shell -- nvim --listen $socket $review .
      else
          env -C $fields[2] nvim --listen $socket $review .
      end
    '';

    functions.wtd = ''
      __wtd wtd $argv
    '';

    functions.wtf = ''
      __wtd wtf $argv
    '';

    functions.wtp = ''
      __wt_cleanup prune $argv
    '';

    plugins = [
      {
        name = "hydro";
        # diff-index reads a touched but unchanged file as modified.
        src = pkgs.applyPatches {
          inherit (pkgs.fishPlugins.hydro) src;
          postPatch = ''
            substituteInPlace conf.d/hydro.fish \
              --replace-fail "git diff-index --quiet HEAD" "git diff --quiet HEAD"
          '';
        };
      }
    ];

    shellInit = ''
      set fish_greeting
      # Pinned copy of `brew shellenv fish` to skip exec'ing brew per shell;
      # re-sync if brew's shellenv output changes.
      set --global --export HOMEBREW_PREFIX /opt/homebrew
      set --global --export HOMEBREW_CELLAR /opt/homebrew/Cellar
      set --global --export HOMEBREW_REPOSITORY /opt/homebrew
      fish_add_path --global --move --path /opt/homebrew/bin /opt/homebrew/sbin
      if test -n "$MANPATH"; set --global --export MANPATH (string replace --regex '^:*(.*?):*$' ':$1' -- "$MANPATH"); end
      if not set --query INFOPATH; set INFOPATH '''; end
      set --global --export INFOPATH /opt/homebrew/share/info $INFOPATH
      if test -d /opt/homebrew/share/fish/completions
        set -p fish_complete_path /opt/homebrew/share/fish/completions
      end
      if test -d /opt/homebrew/share/fish/vendor_completions.d
        set -p fish_complete_path /opt/homebrew/share/fish/vendor_completions.d
      end

      # nix-darwin wires this into PATH via an /etc/profile hook that fish does
      # not read. Prepend it after brew so Nix-provided CLI tools win.
      fish_add_path --global --prepend /run/current-system/sw/bin
    '';

    interactiveShellInit = lib.mkAfter ''
      function fzf-history-widget -d "Show command history"
          set -l fzf_query (commandline)
          set -lx FZF_DEFAULT_OPTS "$FZF_DEFAULT_OPTS --scheme=history --read0 --print0 --no-multi-line --bind=ctrl-r:toggle-sort $FZF_CTRL_R_OPTS"
          set -lx FZF_DEFAULT_OPTS_FILE

          test -z "$fish_private_mode"; and builtin history merge

          if set -l result (builtin history -z | fzf --query "$fzf_query" | string split0)
              commandline -- $result
          end

          commandline --function repaint
      end

      # hydro has no symbol between directory and branch; its git colour
      # code prints there, after hydro's conf.d has set it.
      if set --query DEVENV_ROOT
          set --global _hydro_color_git "• $_hydro_color_git"
      end
    '';
  };

  # Prompt-time devenv activation must run before hydro starts async git jobs.
  xdg.configFile."fish/conf.d/00-devenv.fish".text = ''
    status is-interactive; and devenv hook fish | source
  '';

  # Must sort before plugin-hydro.fish, which reads hydro_symbol_prompt on load.
  xdg.configFile."fish/conf.d/hydro-theme.fish".text = ''
    set --global hydro_symbol_prompt \$
    set --global hydro_symbol_git_dirty ' ±'
    set --global hydro_multiline true
    set --global fish_prompt_pwd_dir_length 10

    if set --query SSH_CONNECTION; or set --query SSH_TTY
        set --global hydro_symbol_start (prompt_hostname)' '
    end
  '';
}
