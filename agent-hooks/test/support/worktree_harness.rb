require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "stringio"
require "tmpdir"

module WorktreeHarness
  BIN = File.realpath(Dir.mktmpdir("agent-worktree-bin"))
  Minitest.after_run { FileUtils.rm_rf(BIN) }

  def setup_worktree_harness
    @tmp = File.realpath(Dir.mktmpdir)
    @home = "#{@tmp}/user-home"
    @state = "#{@tmp}/state"
    @git_log = "#{@tmp}/git.log"
    @devenv_log = "#{@tmp}/devenv.log"
    @nvim_log = "#{@tmp}/nvim.log"
    FileUtils.mkdir_p([@home, @state])
  end

  def teardown_worktree_harness
    FileUtils.rm_rf(@tmp)
  end

  def managed_root(name = "feature")
    root = "#{@home}/Code/worktrees/backend/#{name}"
    FileUtils.mkdir_p(root)
    root
  end

  def worktree_environment(extra = {})
    {
      "HOME" => @home,
      "XDG_STATE_HOME" => @state,
      "PATH" => "#{BIN}:#{ENV.fetch("PATH")}",
      "GIT_LOG" => @git_log,
      "DEVENV_LOG" => @devenv_log,
      "NVIM_LOG" => @nvim_log,
      "GIT_ORIGIN_MARKER" => "#{@tmp}/origin-recovered"
    }.merge(extra)
  end

  def run_worktree_source(
    event,
    extra = nil,
    now: Time.now,
    xdg_state: true,
    **variables
  )
    environment =
      worktree_environment(
        (extra || {}).merge(variables.transform_keys(&:to_s))
      )
    environment.delete("XDG_STATE_HOME") unless xdg_state
    stdout = StringIO.new
    stderr = StringIO.new
    status = nil

    Dir.chdir(@tmp) do
      status =
        AgentHooks::Worktree.run(
          stringify(event),
          env: environment,
          out: stdout,
          err: stderr,
          now: now.to_i
        )
    end

    { status: status, stdout: stdout.string, stderr: stderr.string }
  end

  def run_worktree_process(event, extra = {})
    executable = ENV["AGENT_WORKTREE"]
    command =
      executable ? [executable] : [RbConfig.ruby, "-Ilib", "bin/agent-worktree"]
    stdout, stderr, status =
      Open3.capture3(
        worktree_environment(extra),
        *command,
        stdin_data: JSON.generate(event),
        chdir: File.expand_path("../..", __dir__)
      )
    { status: status.exitstatus, stdout: stdout, stderr: stderr }
  end

  def git_log
    File.file?(@git_log) ? File.readlines(@git_log, chomp: true) : []
  end

  def devenv_log
    File.file?(@devenv_log) ? File.readlines(@devenv_log, chomp: true) : []
  end

  def review_socket(root)
    "#{@state}/agent-nvim/#{Digest::SHA256.hexdigest(root)[0, 16]}.sock"
  end

  def open_review_pane(root)
    FileUtils.mkdir_p("#{@state}/agent-nvim")
    FileUtils.touch(review_socket(root))
  end

  # The hook leaves the Neovim client running. A client started in this process
  # is awaited; one started by the native hook is polled for by count.
  def review_pane_updates(root, count = 0)
    Process.waitall
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    lines = []
    loop do
      lines = File.readlines(@nvim_log, chomp: true) if File.file?(@nvim_log)
      break if lines.size >= count
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    end
    prefix = "--server #{review_socket(root)} --remote-expr "
    lines.map do |line|
      line.delete_prefix(prefix)[
        /\Av:lua\.require'agent_review'\.update\('(.*)'\)\z/,
        1
      ]
    end
  end

  def write_legacy_state(state)
    directory = "#{@state}/agent-worktree"
    FileUtils.mkdir_p(directory)
    File.write("#{directory}/state.json", JSON.generate(state))
  end

  def observe_concurrently(ownerships, at:)
    reader, writer = IO.pipe
    pids =
      ownerships.map do |session, root|
        fork do
          writer.close
          reader.read(1)
          environment =
            worktree_environment("GIT_ROOT" => root, "GIT_ROOT_DELAY" => "0.2")
          event = {
            "hook_event_name" => "PostToolUse",
            "session_id" => session,
            "cwd" => root,
            "tool_input" => {
              "command" => "devenv up"
            }
          }
          status =
            AgentHooks::Worktree.run(
              event,
              out: StringIO.new,
              err: StringIO.new,
              env: environment,
              now: at
            )
          exit! status
        end
      end
    reader.close
    writer.write("x" * ownerships.length)
    writer.close
    statuses = pids.map { |pid| Process.wait2(pid).last }
    raise "concurrent observation failed" unless statuses.all?(&:success?)
  end

  private

  def stringify(value)
    JSON.parse(JSON.generate(value))
  end

  def self.write_fake_commands
    write_executable("git", <<~SH)
      #!/bin/sh
      printf '%s\n' "$*" >> "$GIT_LOG"
      [ "$1" = "-C" ] && [ -d "$2" ] || {
        printf '%s\n' 'fake git expects -C <directory> first' >&2
        exit 129
      }
      if [ -n "${GIT_EXISTING_DESTINATION:-}" ] &&
         [ "$*" = "-C $GIT_EXISTING_DESTINATION rev-parse --path-format=absolute --git-common-dir" ]; then
        [ "${GIT_EXISTING_COMMON_STATUS:-0}" -eq 0 ] || exit "$GIT_EXISTING_COMMON_STATUS"
        printf '%s\n' "$GIT_EXISTING_COMMON_DIR"
        exit 0
      fi
      case "$*" in
        *"rev-parse --path-format=absolute --git-common-dir"*)
          if [ "${GIT_COMMON_STATUS:-0}" -ne 0 ]; then
            printf '%s\n' 'not a repository' >&2
            exit "$GIT_COMMON_STATUS"
          fi
          printf '%s\n' "$GIT_COMMON_DIR"
          ;;
        *"rev-parse --show-toplevel"*)
          [ -z "${GIT_ROOT_DELAY:-}" ] || sleep "$GIT_ROOT_DELAY"
          if [ "${GIT_ROOT_STATUS:-0}" -ne 0 ]; then
            printf '%s\n' "$GIT_ROOT" >&2
            exit "$GIT_ROOT_STATUS"
          fi
          printf '%s\n' "$GIT_ROOT"
          ;;
        *"symbolic-ref --quiet refs/remotes/origin/HEAD"*)
          if [ "${GIT_ORIGIN_RECOVER:-0}" -eq 1 ] && [ ! -e "$GIT_ORIGIN_MARKER" ]; then
            touch "$GIT_ORIGIN_MARKER"
            exit 1
          fi
          [ "${GIT_ORIGIN_STATUS:-0}" -eq 0 ] || exit "$GIT_ORIGIN_STATUS"
          printf '%s\n' "${GIT_ORIGIN_HEAD:-refs/remotes/origin/main}"
          ;;
        *"merge-base --is-ancestor "*)
          [ "$5 $6" = "${GIT_ANCESTOR:-}" ]
          ;;
        *"show-ref --verify --quiet refs/remotes/origin/"*)
          for ref in "$@"; do :; done
          [ -n "${GIT_REMOTE_BRANCH:-}" ] &&
            [ "$ref" = "refs/remotes/origin/$GIT_REMOTE_BRANCH" ]
          ;;
        *"show-ref --verify --quiet refs/heads/"*)
          for ref in "$@"; do :; done
          [ -n "${GIT_LOCAL_BRANCH:-}" ] &&
            [ "$ref" = "refs/heads/$GIT_LOCAL_BRANCH" ]
          ;;
        *"worktree add"*)
          if [ "${GIT_WORKTREE_STATUS:-0}" -ne 0 ]; then
            printf '%s\n' 'worktree failed' >&2
            exit "$GIT_WORKTREE_STATUS"
          fi
          previous=
          for argument in "$@"; do destination=$previous; previous=$argument; done
          [ -d "$(dirname "$destination")" ] || { printf '%s\n' 'worktree parent missing' >&2; exit 1; }
          [ ! -e "$destination" ] || { printf '%s\n' 'worktree destination exists' >&2; exit 1; }
          mkdir "$destination"
          if [ "${CREATE_DEVENV_NIX:-0}" -eq 1 ]; then touch "$destination/devenv.nix"; fi
          ;;
      esac
    SH
    write_executable("nvim", <<~SH)
      #!/bin/sh
      [ -z "${NVIM_LOG:-}" ] || printf '%s\n' "$*" >> "$NVIM_LOG"
      printf '%s\n' 'reply'
      printf '%s\n' 'warning' >&2
    SH
    write_executable("devenv", <<~SH)
      #!/bin/sh
      printf '%s %s\n' "$PWD" "$*" >> "$DEVENV_LOG"
      case "$1" in
        allow)
          if [ -n "${DEVENV_TRUST:-}" ]; then
            trusted=$(cat "$DEVENV_TRUST" 2>/dev/null || true)
            sleep 0.3
            { [ -z "$trusted" ] || printf '%s\n' "$trusted"; printf '%s\n' "$PWD"; } > "$DEVENV_TRUST"
          fi
          if [ "${DEVENV_ALLOW_STATUS:-0}" -ne 0 ]; then printf '%s\n' 'allow command failed' >&2; fi
          exit "${DEVENV_ALLOW_STATUS:-0}"
          ;;
        down)
          case "${DEVENV_DOWN_RESULT:-success}" in
            success) exit 0 ;;
            missing) printf '%s\n' 'No process manager is running' >&2; exit 1 ;;
            failure) printf '%s\n' 'process manager failed' >&2; exit 1 ;;
          esac
          ;;
      esac
    SH
  end

  def self.write_executable(name, content)
    path = "#{BIN}/#{name}"
    File.write(path, content)
    FileUtils.chmod(0o755, path)
    system(path, out: File::NULL, err: File::NULL)
  end

  write_fake_commands
end
