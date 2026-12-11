require "open3"

module AgentHooks
  module Worktree
    module CommandRunner
      Result = Struct.new(:output, :success, keyword_init: true)

      def self.run(command, env, chdir: nil)
        options = {}
        options[:chdir] = chdir if chdir
        output, status = Open3.capture2e(env, *command, **options)
        Result.new(output: output, success: status.success?)
      end
      private_constant :Result
    end
    private_constant :CommandRunner
  end
end
