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
        open("#{directory}/#{session}.lock", File::CREAT, 0o600) do |lock|
          lock.flock(File::LOCK_EX)
          facts = File.file?(path) ? JSON.parse(File.read(path)) : {}
          result = yield facts
          File.write("#{path}.next", JSON.generate(facts))
          File.rename("#{path}.next", path)
          result
        end
      end

      def self.forget(home, session)
        path = "#{home}/.local/state/agent-guard/#{session}"
        FileUtils.rm_f(["#{path}.json", "#{path}.lock"])
      end

      def self.prompt(facts, text)
        blocked = facts.delete("blocked")
        facts["prompt"] = text
        approved = facts.delete("approved")
        if text == "go"
          facts.delete("unpresented")
          facts["pending_reasons"] = approved.fetch("reasons") if approved
        else
          facts.delete("pending_reasons")
        end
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
          facts["edits"] = facts.fetch("edits", []) +
            input.fetch("file_paths") { [input.fetch("file_path")] }
        when "Bash"
          commands.each do |command|
            if command.argv in ["mr-cold-read", file, *]
              paths =
                directories(command, event)
                  .map { |directory| File.expand_path(file, directory) }
                  .select { |path| File.exist?(path) }
                  .map { |path| File.realpath(path) }
              facts["unpresented"] = facts.fetch("unpresented", []) | paths
            elsif command.starts_services?
              facts["devenv"] = devenv_roots(facts) | checkout(command, event)
            elsif command.stops_services?
              facts["devenv"] = devenv_roots(facts) - checkout(command, event)
            end
          end
        end
      end

      # After a cd, Claude Code reports the directory it entered and pi the one
      # it left, so the command ran in one of these.
      def self.directories(command, event)
        [command.directory, event["cwd"]]
      end

      def self.checkout(command, event)
        directories(command, event)
          .map { |directory| GitRepository.current(directory).root }
          .reject(&:empty?)
          .take(1)
      end

      def self.change_writing(facts)
        facts["change_writing"] = true
        facts.delete("edits")
      end

      def self.devenv_roots(facts)
        facts.fetch("devenv", [])
      end

      def self.unpresented?(facts, file)
        facts.fetch("unpresented", []).include?(File.realpath(file))
      end

      def self.approve(facts, command, reasons, proactive:)
        approval = { "command" => command, "reasons" => reasons }
        return true if facts["approved"] == approval

        pending = facts["pending_reasons"]
        if facts["prompt"] == "go" &&
             (pending ? covers?(pending, reasons) : proactive)
          facts["approved"] = approval
          facts.delete("pending_reasons")
          facts.delete("prompt")
          return true
        end

        facts["pending_reasons"] = reasons
        facts.delete("prompt")
        false
      end

      def self.spend(facts, command)
        approved = facts["approved"]
        return unless approved

        facts.delete("approved") if approved.fetch("command") == command
      end

      def self.covers?(pending, reasons)
        reasons.all? { |reason| reasons.count(reason) <= pending.count(reason) }
      end

      def self.change_writing?(facts)
        facts.key?("change_writing")
      end

      def self.merge_request?(facts)
        facts.key?("merge_request")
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

      private_class_method :directories, :checkout, :covers?
      private_constant :DESCRIPTION
    end
    private_constant :Facts
  end
end
