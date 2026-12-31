module AgentHooks
  module Worktree
    module Devenv
      NO_PROCESS_MANAGER = "No process manager is running"

      def self.service_changes(event, env)
        return [] if event["host"] == "codex" && !event["success"].equal?(true)

        input = event.fetch("tool_input")
        source = input["command"]
        cwd = event["cwd"]
        return [] unless source&.include?("devenv") && cwd

        ShellCommand
          .parse(source, cwd: cwd, home: env.fetch("HOME"))
          .commands
          .filter_map do |command|
            stopped =
              command.stops_services? && command.proven &&
                !input["run_in_background"]
            next unless command.starts_services? || stopped

            # Claude Code reports the directory a relative cd entered, so
            # applying that cd again can lead outside any repository.
            path = root(command.directory, env) || root(cwd, env)
            [path, command.starts_services?] if path
          end
      end

      def self.root(directory, env)
        result =
          CommandRunner.run(
            ["git", "-C", directory, "rev-parse", "--show-toplevel"],
            env
          )
        result.output.chomp if result.success
      end

      def self.stop(root, env, err)
        return true unless File.directory?(root)

        result = CommandRunner.run(%w[devenv down], env, chdir: root)
        if result.success || result.output.include?(NO_PROCESS_MANAGER)
          return true
        end

        err.puts(
          "Failed to stop devenv processes for #{root}: #{result.output}"
        )
      end
      private_class_method :root
      private_constant :NO_PROCESS_MANAGER
    end
    private_constant :Devenv
  end
end
