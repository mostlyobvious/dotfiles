require "fileutils"
require "json"

module AgentHooks
  module Guard
    module Facts
      DESCRIPTION = /desc.*\.md\z/i

      def self.update(home, session)
        return yield({}) unless session

        directory = "#{home}/.local/state/agent-guard"
        FileUtils.mkdir_p(directory)
        path = "#{directory}/#{session}.json"
        open("#{directory}/lock", File::CREAT, 0o600) do |lock|
          lock.flock(File::LOCK_EX)
          facts = File.file?(path) ? JSON.parse(File.read(path)) : {}
          result = yield facts
          File.write("#{path}.next", JSON.generate(facts))
          File.rename("#{path}.next", path)
          result
        end
      end

      def self.forget(home, session)
        FileUtils.rm_f("#{home}/.local/state/agent-guard/#{session}.json")
      end

      def self.prompt(facts, text)
        blocked = facts.delete("blocked")
        facts["prompt"] = text
        facts.delete("unpresented")
        blocked
      end

      def self.compact(facts)
        facts.delete("change_writing")
        facts.delete("merge_request")
      end

      def self.block(facts)
        facts["blocked"] = true
      end

      def self.observe(facts, event, commands)
        input = event.fetch("tool_input")
        case event["tool_name"]
        when "Skill"
          case input["skill"]
          when "change-writing"
            change_writing(facts)
          when "merge-request"
            facts["merge_request"] = true
          end
        when "Edit", "Write"
          facts["edits"] = facts.fetch("edits", []) + [input.fetch("file_path")]
        when "Bash"
          commands.each do |command|
            case command.argv
            in ["mr-cold-read", file, *]
              path = File.expand_path(file, event["cwd"])
              facts["unpresented"] = facts.fetch("unpresented", []) + [path]
            in ["devenv", "up", *]
              facts["devenv"] = devenv_roots(facts) |
                [File.realpath(event.fetch("cwd"))]
            in ["devenv", "down", *]
              facts["devenv"] = devenv_roots(facts) -
                [File.realpath(event.fetch("cwd"))]
            else
              nil
            end
          end
        end
      end

      def self.change_writing(facts)
        facts["change_writing"] = true
        facts.delete("edits")
      end

      def self.devenv_roots(facts)
        facts.fetch("devenv", [])
      end

      def self.unpresented?(facts, file)
        facts.fetch("unpresented", []).include?(file)
      end

      def self.approve(facts, command, proactive:)
        if facts["prompt"] == "go" &&
             (
               facts["pending"] == command ||
                 (proactive && !facts.key?("pending"))
             )
          facts.delete("pending")
          facts.delete("prompt")
          return true
        end

        facts["pending"] = command
        facts.delete("prompt")
        false
      end

      def self.change_writing?(facts)
        facts["change_writing"] == true
      end

      def self.merge_request?(facts)
        facts["merge_request"] == true
      end

      def self.description?(path)
        DESCRIPTION.match?(File.basename(path))
      end

      def self.description_edited?(facts, files)
        edits = facts.fetch("edits", [])
        if files.empty?
          edits.any? { |path| description?(path) }
        else
          edits.intersect?(files)
        end
      end

      private_constant :DESCRIPTION
    end
    private_constant :Facts
  end
end
