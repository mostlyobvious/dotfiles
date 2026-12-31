module AgentHooks
  module Guard
    module Codex
      SKILL =
        %r{\Acat ~/\.agents/skills/(commit|merge-request|change-writing)/SKILL\.md\z}

      def self.translate(event)
        event["host"] = "codex"
        return event unless event["hook_event_name"] == "PostToolUse"

        case event["tool_name"]
        when "apply_patch"
          paths = event.fetch("tool_response").to_s.scan(/^[AM] (.+)$/).flatten
          event["tool_name"] = "Edit"
          event["tool_input"] = {
            "file_paths" =>
              paths.map { |path| File.expand_path(path, event.fetch("cwd")) }
          }
        when "Bash"
          observe_shell(event)
        end
        event
      end

      def self.observe_shell(event)
        response = event.fetch("tool_response")
        header = response.to_s.partition("\nOutput:").first
        event["success"] = header.match?(
          /^(?:Exit code: |Process exited with code )0$/
        )
        name = event.dig("tool_input", "command")[SKILL, 1]
        if name && event["success"] && response.include?("---\nname: #{name}\n")
          event["tool_name"] = "Skill"
          event["tool_input"] = { "skill" => name }
        end
      end
      private_class_method :observe_shell
    end
  end
end
