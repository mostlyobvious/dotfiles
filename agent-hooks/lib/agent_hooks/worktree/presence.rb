module AgentHooks
  module Worktree
    module Presence
      ACTIVE_FOR = 4 * 60 * 60
      SUBAGENT = /\Aagent-a\h{16}\z/

      def self.record(state, session:, cwd:, home:, at:)
        sessions = state["presence"] ||= {}
        root = managed_root(cwd, home)
        if root
          sessions[session] = { "root" => root, "at" => at }
        elsif sessions.key?(session)
          sessions.fetch(session)["at"] = at
        end
        expire(state, at)
      end

      def self.release(state, session)
        state["presence"]&.delete(session)
      end

      def self.roots(state, repository:, home:, at:)
        expire(state, at)
        active =
          state
            .fetch("presence")
            .values
            .sort_by { |seen| -seen.fetch("at") }
            .map { |seen| seen.fetch("root") }
            .uniq
            .select { |root| File.directory?(root) }
        local =
          active.select do |root|
            root.start_with?("#{home}/Code/worktrees/#{repository}/")
          end
        local.empty? ? active : local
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
