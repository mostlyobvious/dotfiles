module AgentHooks
  module Worktree
    module Presence
      ACTIVE_FOR = 4 * 60 * 60
      SUBAGENT = /\Aagent-a\h{16}\z/

      def self.record(state, session:, cwd:, home:, at:, status:)
        sessions = state["presence"] ||= {}
        seen = sessions[session]
        root = managed_root(cwd, home) || seen&.fetch("root")
        if root
          sessions[session] = {
            "root" => root,
            "at" => at,
            "status" => status || seen&.dig("status") || "idle"
          }
        end
        expire(state, at)
        sessions[session]
      end

      def self.release(state, session:, at:)
        sessions = state["presence"] ||= {}
        seen = sessions.delete(session)
        return unless seen

        expire(state, at)
        root = seen.fetch("root")
        remaining =
          sessions
            .values
            .select { |candidate| candidate.fetch("root") == root }
            .max_by { |candidate| candidate.fetch("at") }
        { "root" => root, "status" => remaining&.fetch("status", "idle") }
      end

      def self.targets(state, under:, at:)
        expire(state, at)
        state
          .fetch("presence")
          .values
          .sort_by { |seen| -seen.fetch("at") }
          .map { |seen| [seen.fetch("root"), seen.fetch("status", "idle")] }
          .uniq(&:first)
          .select do |root, _status|
            root.start_with?(under) && File.directory?(root)
          end
      end

      def self.expire(state, at)
        sessions = state["presence"] ||= {}
        sessions.delete_if do |_session, seen|
          seen.fetch("at") < at - ACTIVE_FOR
        end
      end

      def self.managed_root(cwd, home)
        prefix = "#{home}/Code/worktrees/"
        return unless cwd&.start_with?(prefix)

        repository, name = cwd.delete_prefix(prefix).split("/")
        return if name.nil? || SUBAGENT.match?(name)

        "#{prefix}#{repository}/#{name}"
      end

      private_class_method :expire, :managed_root
      private_constant :ACTIVE_FOR, :SUBAGENT
    end
    private_constant :Presence
  end
end
