module AgentHooks
  module Worktree
    module Review
      def self.socket(env, root)
        name = Digest::SHA256.hexdigest(root)[0, 16]
        File.join(StateFile.state_home(env), "agent-nvim", "#{name}.sock")
      end

      def self.notify(env, root, status)
        socket = socket(env, root)
        return unless File.exist?(socket)

        spawn(
          env,
          "nvim",
          "--server",
          socket,
          "--remote-expr",
          "v:lua.require'agent_review'.update('#{status}')",
          out: File::NULL,
          err: File::NULL
        )
      end
    end
    private_constant :Review
  end
end
