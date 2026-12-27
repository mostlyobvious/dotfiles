require "digest"
require "agent_hooks/shell_command"
require "agent_hooks/worktree/command_runner"
require "agent_hooks/worktree/creator"
require "agent_hooks/worktree/devenv"
require "agent_hooks/worktree/lease_decider"
require "agent_hooks/worktree/presence"
require "agent_hooks/worktree/review"
require "agent_hooks/worktree/state_file"

module AgentHooks
  module Worktree
    STALE_AFTER = 7 * 24 * 60 * 60
    STATUS = {
      "Heartbeat" => "working",
      "UserPromptSubmit" => "working",
      "Stop" => "idle",
      "StopFailure" => "idle",
      "Interrupt" => "idle",
      "idle_prompt" => "idle",
      "permission_prompt" => "waiting"
    }
    def self.run(event, env:, out:, err:, now:)
      case name = event.fetch("hook_event_name")
      when "WorktreeCreate"
        Creator.call(event, env, out, err)
      when "PostToolUse"
        observe(event, env, err, now)
      when "Heartbeat", "SessionStart", "UserPromptSubmit", "Stop",
           "StopFailure", "Interrupt", "Notification"
        status = STATUS[event.fetch("notification_type", name)]
        heartbeat(event, env, err, now, status)
      when "SessionEnd"
        finish(event, env, err, now)
      when "ReviewTargets"
        review_targets(event, env, out, err, now)
      else
        0
      end
    end

    def self.observe(event, env, err, timestamp)
      session = event["session_id"]
      return 0 unless session

      StateFile.update(env) do |state|
        announce(state, event, env, timestamp, "working")
        LeaseDecider.apply(
          state,
          type: :record_activity,
          session: session,
          at: timestamp
        )
        LeaseDecider.apply(
          state,
          type: :expire_leases,
          before: timestamp - STALE_AFTER
        )

        root = Devenv.started_root(event, env)
        if root&.start_with?("#{env.fetch("HOME")}/Code/worktrees/")
          LeaseDecider.apply(
            state,
            type: :record_devenv_started,
            root: root,
            session: session,
            at: timestamp
          )
        end

        reconcile(state, env, err)
      end
    end

    def self.heartbeat(event, env, err, timestamp, status)
      session = event["session_id"]
      return 0 unless session

      StateFile.update(env) do |state|
        announce(state, event, env, timestamp, status)
        LeaseDecider.apply(
          state,
          type: :record_activity,
          session: session,
          at: timestamp
        )
        LeaseDecider.apply(
          state,
          type: :expire_leases,
          before: timestamp - STALE_AFTER
        )
        reconcile(state, env, err)
      end
    end

    def self.finish(event, env, err, timestamp)
      session = event["session_id"]
      return 0 unless session

      StateFile.update(env) do |state|
        LeaseDecider.apply(state, type: :end_session, session: session)
        seen = Presence.release(state, session: session, at: timestamp)
        Review.notify(env, seen.fetch("root"), seen.fetch("status")) if seen
        reconcile(state, env, err)
      end
    end

    def self.announce(state, event, env, timestamp, status)
      seen =
        Presence.record(
          state,
          session: event.fetch("session_id"),
          cwd: event["cwd"],
          home: env.fetch("HOME"),
          at: timestamp,
          status: status
        )
      Review.notify(env, seen.fetch("root"), seen.fetch("status")) if seen
    end

    def self.reconcile(state, env, err)
      LeaseDecider
        .unowned_roots(state)
        .each do |root|
          if Devenv.stop(root, env, err)
            LeaseDecider.apply(state, type: :remove_root, root: root)
          end
        end
    end

    def self.review_targets(event, env, out, err, timestamp)
      directory = event.fetch("root")
      targets =
        if directory
          explicit_root(directory, env, err)
        else
          active_targets(event, env, timestamp)
        end
      return 1 unless targets

      targets.each do |root, status|
        out.puts("#{Review.socket(env, root)}\t#{root}\t#{status}")
      end
      0
    end

    def self.explicit_root(directory, env, err)
      unless File.directory?(directory)
        err.puts("No directory at #{directory}.")
        return
      end

      result =
        CommandRunner.run(
          ["git", "-C", directory, "rev-parse", "--show-toplevel"],
          env
        )
      [result.success ? result.output.chomp : directory]
    end

    def self.active_targets(event, env, timestamp)
      result =
        CommandRunner.run(
          [
            "git",
            "-C",
            event.fetch("cwd"),
            "rev-parse",
            "--path-format=absolute",
            "--git-common-dir"
          ],
          env
        )
      under = "#{env.fetch("HOME")}/Code/worktrees/"
      under +=
        "#{File.basename(File.dirname(result.output))}/" if result.success
      targets = nil
      StateFile.update(env) do |state|
        targets = Presence.targets(state, under: under, at: timestamp)
      end
      targets
    end

    private_class_method :observe,
                         :heartbeat,
                         :finish,
                         :announce,
                         :reconcile,
                         :review_targets,
                         :explicit_root,
                         :active_targets
    private_constant :STALE_AFTER, :STATUS
  end
end
