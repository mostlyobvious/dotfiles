require "fileutils"
require "json"
require "minitest/autorun"
require "mutant/minitest/coverage"
require "tmpdir"
require_relative "../../lib/agent_hooks/guard"
require_relative "repositories"

module AgentHooks
  module GuardHelpers
    include Repositories

    ATTRIBUTION_MESSAGE =
      "BLOCKED: commit messages and MR/PR descriptions must not credit Claude or Anthropic as co-author or generator.\n"
    CHANGE_WRITING_MESSAGE =
      "BLOCKED: commit messages, MR/PR descriptions, artifacts, and Linear prose require the change-writing skill first: invoke it with the Skill tool (pi: read its SKILL.md). For an MR/PR description, invoke it again after the latest description edit.\n"
    MERGE_REQUEST_SKILL_MESSAGE =
      "BLOCKED: MR/PR descriptions require the merge-request skill first: invoke it with the Skill tool (pi: read its SKILL.md).\n"
    MR_REMINDER =
      "If the pushed branch has an open MR, compare its description with the new diff and propose an update when they disagree (merge-request skill)."
    WORKTREE_MESSAGE =
      "BLOCKED: call EnterWorktree with {\"name\":\"<worktree name>\"} instead of git worktree add so every command starts in the worktree. For another repository's worktree, run git -C <repository> worktree add ~/Code/worktrees/<repository name>/<name>.\n"
    COMMIT_FILE_MESSAGE =
      "BLOCKED: write commit messages to a file and pass it with git commit -F.\n"
    MR_SCRIPT_MESSAGE =
      "BLOCKED: open GitLab merge requests through a shell script that passes the approved file with --description-file <file>.\n"
    MR_SQUASH_MESSAGE =
      "BLOCKED: GitLab merge request creation requires --squash-before-merge=false.\n"
    DEVENV_DETACH_MESSAGE =
      "BLOCKED: start worktree services with devenv up -d.\n"
    DEVENV_ROOT_MESSAGE = "BLOCKED: run devenv up -d from the worktree root.\n"
    DEVENV_RUNNING_MESSAGE =
      "BLOCKED: this session already started devenv services in this worktree, and they run until the session ends. Run the next command without devenv up -d. If a service stopped, run devenv down, then devenv up -d.\n"
    PYTHON_DEVENV_MESSAGE =
      "BLOCKED: run Python project commands through devenv shell -- so they use this worktree's environment.\n"
    MAIN_CHECKOUT_UV_MESSAGE =
      "BLOCKED: run uv in a linked worktree, or add --no-sync --locked for read-only inspection in the main checkout.\n"
    PRODUCTION_EXEC_MESSAGE =
      "BLOCKED: kubectl exec runs Ruby (rails, rake, ruby, irb) in a production pod, which is the user's to run. Show the user the exact command instead. For another cluster, name it literally with --context.\n"
    FORCE_PUSH_REASON =
      "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."

    def artifact(
      tool_name: "Artifact",
      home: "/Users/agent",
      session: nil,
      **tool_input
    )
      guarded_tool(tool_name, tool_input, home: home, session: session)
    end

    def guarded_tool(tool_name, tool_input, home: "/Users/agent", session: nil)
      status, message, =
        Guard.run(
          {
            "hook_event_name" => "PreToolUse",
            "session_id" => session,
            "tool_name" => tool_name,
            "tool_input" => tool_input.transform_keys(&:to_s),
            "cwd" => "/tmp"
          },
          home
        )
      [status, message]
    end

    def with_session
      Dir.mktmpdir { |home| yield home, "session" }
    end

    def prompt(home, session, text)
      Guard.run(
        {
          "hook_event_name" => "UserPromptSubmit",
          "session_id" => session,
          "prompt" => text
        },
        home
      )
    end

    def observe(home, session, tool_name, **tool_input)
      Guard.run(
        {
          "hook_event_name" => "PostToolUse",
          "session_id" => session,
          "tool_name" => tool_name,
          "tool_input" => tool_input.transform_keys(&:to_s)
        },
        home
      )
    end

    def change_writing(home, session)
      observe(home, session, "Skill", skill: "change-writing")
    end

    def cold_read(home, session, file, **event)
      record_read(home, File.expand_path(file, event.fetch(:cwd, Dir.pwd)))
      Guard.run(
        {
          "hook_event_name" => "PostToolUse",
          "session_id" => session,
          "tool_name" => "Bash",
          "tool_input" => {
            "command" => "mr-cold-read #{file}"
          }
        }.merge(event.transform_keys(&:to_s)),
        home
      )
    end

    def record_read(home, path)
      return unless File.file?(path)

      copy = ColdRead.copy(home, path)
      FileUtils.mkdir_p(File.dirname(copy))
      FileUtils.cp(path, copy)
    end

    def cold_read_blocked(*files)
      [
        2,
        "BLOCKED: no fresh reader has read #{files.join(", ")} since its last edit. Run mr-cold-read <file>, apply the cuts and fixes you agree with, and rerun it after any edit. Show the user the findings you left unapplied when you present the description.\n"
      ]
    end

    def unpresented_blocked(*files)
      [
        2,
        "BLOCKED: the user has not replied since the fresh reader read #{files.join(", ")}. Present the description with the findings you left unapplied, then publish after the user replies.\n"
      ]
    end

    def reply(home, session)
      prompt(home, session, "publish it")
    end

    def merge_request(home, session)
      observe(home, session, "Skill", skill: "merge-request")
    end

    def compact(home, session)
      Guard.run(
        { "hook_event_name" => "PostCompact", "session_id" => session },
        home
      )
    end

    def finish(home, session)
      Guard.run(
        { "hook_event_name" => "SessionEnd", "session_id" => session },
        home
      )
    end

    def facts_file(home, session)
      "#{home}/.local/state/agent-guard/#{session}.json"
    end

    def with_repository(name, branch:)
      Dir.mktmpdir do |home|
        root = "#{home}/Code/#{name}"
        FileUtils.mkdir_p(root)
        system(
          "git",
          "init",
          "--quiet",
          "--initial-branch=#{branch}",
          root,
          out: File::NULL,
          err: File::NULL
        ) or raise "git init failed"
        yield root, home
      end
    end

    def with_worktree
      Dir.mktmpdir do |home|
        root = "#{home}/Code/worktrees/backend/feature"
        FileUtils.mkdir_p(root)
        system(
          "git",
          "init",
          "--quiet",
          "--initial-branch=feature",
          root,
          out: File::NULL,
          err: File::NULL
        ) or raise "git init failed"
        yield root, home
      end
    end

    def create_worktree(cwd, name)
      [
        2,
        "BLOCKED: this session runs in #{cwd}. Call EnterWorktree with {\"name\":\"#{name}\"} to create or reuse the worktree; if it reports \"Already in a worktree session\", call ExitWorktree with {\"action\":\"keep\"} first. Then rerun the command without cd.\n"
      ]
    end

    def with_commit_message(message)
      Dir.mktmpdir do |directory|
        path = "#{directory}/message"
        File.write(path, message)
        yield path
      end
    end

    def commit_format(*problems)
      [2, "BLOCKED: fix the commit message: #{problems.join("; ")}.\n"]
    end

    def blocked
      [2, WORKTREE_MESSAGE]
    end

    def main_checkout_blocked(command)
      policy_blocked(
        command,
        "runs git in the main checkout from a linked worktree, which Claude Code refuses. From the worktree, run git fetch origin, then read with git show origin/<branch>:<path> or git ls-tree origin/<branch>."
      )
    end

    def cannot_inspect(reason)
      "BLOCKED: agent-guard cannot inspect this command: #{reason}. Fix the syntax, or run the substituted command first and write its result into this command literally.\n"
    end

    def policy_blocked(command, reason)
      [2, "BLOCKED: '#{command}' #{reason}\n"]
    end

    def needs_go(command, reason)
      [
        2,
        "BLOCKED: '#{command}' #{reason} Ask the user for exact 'go', then retry.\n"
      ]
    end

    def reminder(message)
      {
        "hookSpecificOutput" => {
          "hookEventName" => "PostToolUse",
          "additionalContext" => message
        }
      }
    end

    def alert(line, message)
      "#{line}:1:ChangeWriting.Rule:#{message}"
    end

    def with_linter(reporting: nil, failing_with: nil)
      Dir.mktmpdir do |bin|
        record = "#{bin}/record"
        output =
          if failing_with
            "echo '#{failing_with}' >&2; exit 2"
          else
            lines =
              reporting.flat_map do |file, alerts|
                alerts.map { |alert| "#{file}:#{alert}\n" }
              end
            "printf '%s' '#{lines.join}'; #{lines.empty? ? "" : "exit 1"}"
          end
        lint = "#{bin}/change-writing-lint"
        File.write(
          lint,
          "#!/bin/sh\nprintf 'arguments:%s\\n' \"$*\" > #{record}\n" \
            "[ \"$#\" -eq 0 ] && cat >> #{record}\n#{output}\n"
        )
        File.chmod(0o755, lint)
        yield lint, record
      end
    end

    def shell_edit_blocked(command)
      [
        2,
        "BLOCKED: '#{command}' edits files through an in-place shell command. Use Edit for existing files or Write for new files and complete rewrites. A scratch file passes when every file is named by its literal path under /tmp or /private/tmp.\n"
      ]
    end

    def call(
      command,
      cwd: "/tmp/repository",
      home: "/Users/agent",
      skills: false,
      presented: [],
      lint: nil,
      **event
    )
      if skills
        return(
          with_session do |session_home, session|
            change_writing(session_home, session)
            merge_request(session_home, session)
            presented.each { |file| cold_read(session_home, session, file) }
            reply(session_home, session) if presented.any?
            call(
              command,
              cwd: cwd,
              home: session_home,
              lint: lint,
              session_id: session,
              **event
            )
          end
        )
      end

      status, message, =
        Guard.run(
          {
            "hook_event_name" => "PreToolUse",
            "tool_input" => {
              "command" => command
            },
            "cwd" => cwd
          }.merge(event.transform_keys(&:to_s)),
          home,
          lint: lint
        )
      [status, message]
    end
  end
end
