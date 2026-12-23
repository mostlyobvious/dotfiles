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

    functions.no_sleep_more_science = ''
      caffeinate -dimsu -t 3600
    '';

    functions.wt = ''
      set -l code "$HOME/Code"
      set -l root "$code/worktrees"
      set -l entries

      set -l common_dir (git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
      if test $status -eq 0
          set -l main_root (dirname "$common_dir")
          set -l repo (basename "$main_root")
          set -l main_checkout (string replace -- "$code/" "" "$main_root")

          if string match --quiet "$root/$repo/*" (pwd); and test "$main_checkout" != "$main_root"
              set entries $entries "$main_checkout"
          end

      end

      if test -d "$root"
          for worktree in (fd --base-directory "$root" --max-depth 2 --min-depth 2 --type directory .)
              if not contains -- "$worktree" $entries
                  set entries $entries "$worktree"
              end
          end
      end

      if test (count $entries) -eq 0
          echo "No worktrees or checkouts in $code" >&2
          return 1
      end

      set -l selected (printf "%s\n" $entries | fzf --no-sort)

      if test -z "$selected"
          return
      end

      if test -d "$code/$selected"
          cd "$code/$selected"
      else
          cd "$root/$selected"
      end

      if functions --query _devenv_hook
          _devenv_hook
      end
    '';

    functions.wtc = ''
      if test (count $argv) -ne 1
          echo "Usage: wtc <branch>" >&2
          return 2
      end

      set -l branch $argv[1]
      set -l common_dir (git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
      if test $status -ne 0
          echo "Not in a git repository" >&2
          return 1
      end

      set -l main_root (dirname "$common_dir")
      set -l repo (basename "$main_root")
      set -l name (string replace -ar '[^A-Za-z0-9._-]' - -- "$branch")
      set -l dest "$HOME/Code/worktrees/$repo/$name"

      if test -e "$dest"
          echo "Worktree path already exists: $dest" >&2
          return 1
      end

      mkdir -p (dirname "$dest")

      if git -C "$main_root" show-ref --verify --quiet "refs/heads/$branch"
          git -C "$main_root" worktree add "$dest" "$branch"; or return
      else
          set -l origin_head (git -C "$main_root" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null)
          if test -z "$origin_head"
              git -C "$main_root" remote set-head origin --auto >/dev/null 2>&1
              set origin_head (git -C "$main_root" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null)
          end

          set -l base_ref (string replace refs/remotes/ "" -- "$origin_head")
          if test -z "$base_ref"
              set base_ref HEAD
          end

          git -C "$main_root" worktree add -b "$branch" "$dest" "$base_ref"; or return
      end

      cd "$dest"

      if test -f devenv.nix
          devenv allow; or return
      end
    '';

    functions.__wtd = ''
      set -l force 0
      set -l command wtd
      if test (count $argv) -gt 0; and test "$argv[1]" = --force
          set force 1
          set command wtf
          set --erase argv[1]
      end

      if test (count $argv) -gt 1
          echo "Usage: $command [repo/worktree]" >&2
          return 2
      end

      set -l root "$HOME/Code/worktrees"
      if not test -d "$root"
          echo "No worktrees in $root" >&2
          return 1
      end

      set -l selected $argv[1]
      if test -z "$selected"
          set selected (
              fd --base-directory "$root" --max-depth 2 --min-depth 2 --type directory . \
                  | fzf \
                      --preview "git -C '$root'/{} status --short --branch; echo; git -C '$root'/{} diff --stat HEAD"
          )
      end

      if test -z "$selected"
          return
      end

      set -l path "$root/$selected"
      if not test -d "$path"
          echo "No worktree at $path" >&2
          return 1
      end

      set -l branch (git -C "$path" branch --show-current)
      set -l common_dir (git -C "$path" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
      set -l main_root (dirname "$common_dir")
      set -l origin_head (git -C "$main_root" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null)
      set -l default_branch (string replace -r '^refs/remotes/[^/]+/' "" -- "$origin_head")

      if test -z "$default_branch"
          set default_branch (git -C "$main_root" symbolic-ref --short HEAD 2>/dev/null)
      end

      set -l current_dir (pwd -P)
      set -l resolved_path (path resolve "$path")
      if string match --quiet -- "$resolved_path" "$current_dir"; or string match --quiet -- "$resolved_path/*" "$current_dir"
          cd "$main_root"; or return
      end

      if test $force -eq 1
          git -C "$main_root" worktree remove --force "$path"; or return
      else
          git -C "$main_root" worktree remove "$path"; or return
      end

      if test -n "$branch"; and test "$branch" != "$default_branch"
          if test $force -eq 1
              git -C "$main_root" branch -D "$branch"; or true
          else
              git -C "$main_root" branch -d "$branch"; or true
          end
      end
    '';

    functions.ae = ''
      if test (count $argv) -gt 1
          echo "Usage: ae [directory]" >&2
          return 2
      end

      set -l targets (
          jq --null-input --compact-output --arg cwd (pwd) \
              '{hook_event_name: "ReviewTargets", cwd: $cwd, root: $ARGS.positional[0]}' \
              --args (path resolve -- $argv) \
              | ${lib.getExe agentWorktree}
      ); or return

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
      __wtd $argv
    '';

    functions.wtf = ''
      __wtd --force $argv
    '';

    functions.wtp = ''
      if test (count $argv) -gt 0
          echo "Usage: wtp" >&2
          return 2
      end

      set -l mains
      for line in (worktree-mrs | tail -n +2)
          set -l row (string split \t -- $line)
          if test "$row[5]" = error
              set row (string split \t -- (worktree-mrs --row $row[2]))
          end

          if not contains -- "$row[5]" merged closed; or test "$row[6]" != 0
              printf 'kept\t%s\t%s, %s uncommitted\n' $row[2] $row[5] $row[6]
              continue
          end

          set -l current_dir (pwd -P)
          if string match --quiet -- "$row[2]" "$current_dir"; or string match --quiet -- "$row[2]/*" "$current_dir"
              cd $row[1]; or return
          end

          if test -f $row[2]/devenv.nix
              env -C $row[2] devenv down >/dev/null 2>&1
          end

          git -C $row[1] worktree remove $row[2]; or continue
          git -C $row[1] branch -D $row[3] >/dev/null; or true
          contains -- $row[1] $mains; or set -a mains $row[1]
          printf 'removed\t%s\t%s\t%s\n' $row[2] $row[5] $row[4]
      end

      for main in $mains
          git -C $main worktree prune
      end
    '';

    # Upstream hydro prompt; local deviations go through its public
    # variables (see conf.d/hydro-theme.fish below), no forked functions.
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
    ''
    + lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
      # Pinned copy of `brew shellenv fish` to skip exec'ing brew per shell;
      # re-sync if brew's shellenv output changes.
      set --global --export HOMEBREW_PREFIX /opt/homebrew
      set --global --export HOMEBREW_CELLAR /opt/homebrew/Cellar
      set --global --export HOMEBREW_REPOSITORY /opt/homebrew
      fish_add_path --global --move --path /opt/homebrew/bin /opt/homebrew/sbin
      if test -n "$MANPATH[1]"; set --global --export MANPATH ''' $MANPATH; end
      if not contains /opt/homebrew/share/info $INFOPATH
        set --global --export INFOPATH /opt/homebrew/share/info $INFOPATH
      end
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
    status is-interactive; and ${pkgs.devenv}/bin/devenv hook fish | source
  '';

  # Named to sort before plugin-hydro.fish: hydro bakes hydro_symbol_prompt
  # into _hydro_status as its conf.d loads, so the overrides must exist first.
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
