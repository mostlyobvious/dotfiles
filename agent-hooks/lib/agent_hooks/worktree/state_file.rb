require "fileutils"
require "json"

module AgentHooks
  module Worktree
    def self.service_roots(home)
      recorded_state(home).fetch("roots").keys
    end

    def self.owned_by_another?(home, root, session)
      LeaseDecider.owned_by_another?(
        recorded_state(home),
        root: root,
        session: session
      )
    end

    def self.recorded_state(home)
      env = { "HOME" => home, "XDG_STATE_HOME" => ENV["XDG_STATE_HOME"] }
      StateFile.read(env)
    end
    private_class_method :recorded_state

    module StateFile
      def self.read(env)
        load(File.join(state_home(env), "agent-worktree/state.json"))
      end

      def self.update(env)
        locked(env) do |directory|
          path = "#{directory}/state.json"
          state = load(path)
          yield state
          File.write("#{path}.next", JSON.generate(state))
          File.rename("#{path}.next", path)
        end
      end

      def self.locked(env)
        directory = File.join(state_home(env), "agent-worktree")
        FileUtils.mkdir_p(directory)
        lock = File.new("#{directory}/lock", File::CREAT, 0o600)
        begin
          lock.flock(File::LOCK_EX)
          yield directory
        ensure
          lock.close
        end
      end

      def self.state_home(env)
        env["XDG_STATE_HOME"] || File.join(env.fetch("HOME"), ".local", "state")
      end

      def self.load(path)
        return { "roots" => {} } unless File.file?(path)

        normalize(JSON.parse(File.read(path)))
      end

      def self.normalize(state)
        return state unless state.key?("sessions")

        seen = state.fetch("seen")
        roots =
          state
            .fetch("roots")
            .to_h do |root, sessions|
              owners =
                sessions.to_h { |session| [session, seen.fetch(session)] }
              [root, { "owners" => owners }]
            end
        { "roots" => roots }
      end

      private_class_method :normalize
    end
    private_constant :StateFile
  end
end
