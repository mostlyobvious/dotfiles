require "digest"
require "agent_hooks/shell_command"
require "agent_hooks/git_repository"
require "agent_hooks/worktree/path"
require "agent_hooks/worktree/command_runner"
require "agent_hooks/worktree/creator"
require "agent_hooks/worktree/cleanup"
require "agent_hooks/worktree/devenv"
require "agent_hooks/worktree/lease_decider"
require "agent_hooks/worktree/presence"
require "agent_hooks/worktree/review"
require "agent_hooks/worktree/state_file"

module AgentHooks
  module Worktree
    STATUS = {
      "Heartbeat" => "working",
      "UserPromptSubmit" => "working",
      "Stop" => "idle",
      "StopFailure" => "idle",
      "Interrupt" => "idle",
      "idle_prompt" => "idle",
      "permission_prompt" => "waiting"
    }

    def self.cli(args, env:, out:, err:, now:)
      case args
      in ["create", name] if !["", ".", ".."].include?(name) &&
           !name.start_with?("-")
        Creator.call(
          { "name" => name, "host" => "cli", "cwd" => Dir.pwd },
          env,
          out,
          err
        )
      in ["list"]
        Path.list(env, out)
      in ["targets"] | ["targets", String]
        review_targets(args[1], env, out, err, now)
      in ["remove", name] if !name.start_with?("-")
        Cleanup.new(env, out, err).run([name], :remove)
      in ["remove", "--force", name]
        Cleanup.new(env, out, err).run([name], :force)
      in ["prune", "--dry-run", *names]
        Cleanup.new(env, out, err).run(names, :prune, preview: true)
      in ["prune", *names]
        Cleanup.new(env, out, err).run(names, :prune)
      else
        err.puts(
          "Usage: agent-worktree create <name> | list | targets [directory] | remove [--force] <repo/name[:tip]> | prune [--dry-run] [repo/name[:tip] ...]"
        )
        2
      end
    end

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
      else
        0
      end
    end

    def self.observe(event, env, err, timestamp)
      session = event["session_id"]
      return 0 unless session

      transition(env, err) do |state|
        announce(state, event, env, timestamp, "working")
        LeaseDecider.record_activity(state, session: session, at: timestamp)

        worktrees = Path.base(env.fetch("HOME"))
        Devenv
          .service_changes(event, env)
          .each do |root, started|
            next unless root.start_with?(worktrees)

            LeaseDecider.apply(
              state,
              type: started ? :record_devenv_started : :record_devenv_stopped,
              root: root,
              session: session,
              at: timestamp
            )
          end
      end
    end

    def self.heartbeat(event, env, err, timestamp, status)
      session = event["session_id"]
      return 0 unless session

      transition(env, err) do |state|
        announce(state, event, env, timestamp, status)
        LeaseDecider.record_activity(state, session: session, at: timestamp)
      end
    end

    def self.finish(event, env, err, timestamp)
      session = event["session_id"]
      return 0 unless session

      transition(env, err) do |state|
        LeaseDecider.apply(state, type: :end_session, session: session)
        seen = Presence.release(state, session: session, at: timestamp)
        Review.notify(env, seen.fetch("root"), seen.fetch("status")) if seen
      end
    end

    # Saves the change first, because the host can kill the hook while
    # devenv down runs.
    def self.transition(env, err)
      StateFile.update(env) { |state| yield state }
      StateFile.update(env) { |state| reconcile(state, env, err) }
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

    def self.review_targets(directory, env, out, err, timestamp)
      targets =
        if directory
          explicit_root(directory, env, err)
        else
          active_targets(env, timestamp)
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

      [GitRepository.root(directory, env) || File.realpath(directory)]
    end

    def self.active_targets(env, timestamp)
      common = GitRepository.common_dir(Dir.pwd, env)
      home = env.fetch("HOME")
      under = common ? Path.under(home, File.dirname(common)) : Path.base(home)
      targets = nil
      StateFile.update(env) do |state|
        targets = Presence.targets(state, under: under, at: timestamp)
      end
      targets
    end

    private_class_method :observe,
                         :heartbeat,
                         :finish,
                         :transition,
                         :announce,
                         :reconcile,
                         :review_targets,
                         :explicit_root,
                         :active_targets
    private_constant :STATUS
  end
end
