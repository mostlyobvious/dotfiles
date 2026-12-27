module AgentHooks
  module Worktree
    module Devenv
      NO_PROCESS_MANAGER = "No process manager is running"

      def self.started_root(event, env)
        case [event.fetch("tool_input").dig("command"), event["cwd"]]
        in [String => command, String => cwd] if starts?(command)
          result =
            CommandRunner.run(
              ["git", "-C", cwd, "rev-parse", "--show-toplevel"],
              env
            )
          result.output.chomp if result.success
        else
        end
      end

      def self.starts?(source)
        source.include?("devenv") &&
          ShellCommand
            .parse(source)
            .commands
            .any? do |command|
              command.argv in
                ["devenv", "up", *] | ["devenv", "processes", "up", *]
            end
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
      private_class_method :starts?
      private_constant :NO_PROCESS_MANAGER
    end
    private_constant :Devenv
  end
end
