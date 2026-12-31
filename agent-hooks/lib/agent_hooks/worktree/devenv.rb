module AgentHooks
  module Worktree
    module Devenv
      NO_PROCESS_MANAGER = "No process manager is running"

      def self.started_roots(event, env)
        source = event.fetch("tool_input")["command"]
        cwd = event["cwd"]
        return [] unless source&.include?("devenv") && cwd

        ShellCommand
          .parse(source, cwd: cwd, home: env.fetch("HOME"))
          .commands
          .filter_map do |command|
            next unless starts?(command)

            # Claude Code reports the directory a relative cd entered, so
            # applying that cd again can lead outside any repository.
            root(command.directory, env) || root(cwd, env)
          end
      end

      def self.starts?(command)
        command.argv in ["devenv", "up", *] | ["devenv", "processes", "up", *]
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
      private_class_method :starts?, :root
      private_constant :NO_PROCESS_MANAGER
    end
    private_constant :Devenv
  end
end
