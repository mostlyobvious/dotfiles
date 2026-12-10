require "digest"
require "agent_hooks/worktree/command_runner"
require "agent_hooks/worktree/creator"
require "agent_hooks/worktree/devenv"
require "agent_hooks/worktree/lease_decider"
require "agent_hooks/worktree/presence"
require "agent_hooks/worktree/state_file"

module AgentHooks
  module Worktree
    STALE_AFTER = 7 * 24 * 60 * 60
    def self.run(event, env:, out:, err:, now:)
      case event.fetch("hook_event_name")
      when "WorktreeCreate"
        Creator.call(event, env, out, err)
      when "PostToolUse"
        observe(event, env, err, now)
      when "Heartbeat", "SessionStart", "UserPromptSubmit"
        heartbeat(event, env, err, now)
      when "SessionEnd"
        finish(event, env, err)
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
        Presence.record(
          state,
          session: session,
          cwd: event["cwd"],
          home: env.fetch("HOME"),
          at: timestamp
        )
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

        root = Devenv.started_root(event)
        if root&.start_with?("#{env.fetch("HOME")}/Code/worktrees/")
          LeaseDecider.apply(
            state,
            type: :record_devenv_started,
            root: root,
            session: session,
            at: timestamp
          )
        end

        reconcile(state, err)
      end
    end

    def self.heartbeat(event, env, err, timestamp)
      session = event["session_id"]
      return 0 unless session

      StateFile.update(env) do |state|
        Presence.record(
          state,
          session: session,
          cwd: event["cwd"],
          home: env.fetch("HOME"),
          at: timestamp
        )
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
        reconcile(state, err)
      end
    end

    def self.finish(event, env, err)
      session = event["session_id"]
      return 0 unless session

      StateFile.update(env) do |state|
        LeaseDecider.apply(state, type: :end_session, session: session)
        Presence.release(state, session)
        reconcile(state, err)
      end
    end

    def self.reconcile(state, err)
      LeaseDecider
        .unowned_roots(state)
        .each do |root|
          if Devenv.stop(root, err)
            LeaseDecider.apply(state, type: :remove_root, root: root)
          end
        end
    end

    def self.review_targets(event, env, out, err, timestamp)
      directory = event.fetch("root")
      roots =
        if directory
          explicit_root(directory, err)
        else
          active_roots(event, env, timestamp)
        end
      return 1 unless roots

      sockets = File.join(StateFile.state_home(env), "agent-nvim")
      roots.each do |root|
        name = Digest::SHA256.hexdigest(root)[0, 16]
        out.puts("#{sockets}/#{name}.sock\t#{root}")
      end
      0
    end

    def self.explicit_root(directory, err)
      unless File.directory?(directory)
        err.puts("No directory at #{directory}.")
        return
      end

      result =
        CommandRunner.run(
          ["git", "-C", directory, "rev-parse", "--show-toplevel"]
        )
      [result.success ? result.output.chomp : directory]
    end

    def self.active_roots(event, env, timestamp)
      result =
        CommandRunner.run(
          [
            "git",
            "-C",
            event.fetch("cwd"),
            "rev-parse",
            "--path-format=absolute",
            "--git-common-dir"
          ]
        )
      repository = File.basename(File.dirname(result.output))
      roots = nil
      StateFile.update(env) do |state|
        roots =
          Presence.roots(
            state,
            repository: repository,
            home: env.fetch("HOME"),
            at: timestamp
          )
      end
      roots
    end

    private_class_method :observe,
                         :heartbeat,
                         :finish,
                         :reconcile,
                         :review_targets,
                         :explicit_root,
                         :active_roots
    private_constant :STALE_AFTER
  end
end
