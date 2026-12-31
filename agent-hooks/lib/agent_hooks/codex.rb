module AgentHooks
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
      command = event.fetch("tool_input").fetch("command")
      # Codex sends raw shell output without an exit status, even on failure.
      event["success"] = command.end_with?(" && echo agent-ok") &&
        response.to_s.lines.last&.chomp == "agent-ok"
      name = command[SKILL, 1]
      if name && response.to_s.start_with?("---\nname: #{name}\n")
        event["tool_name"] = "Skill"
        event["tool_input"] = { "skill" => name }
      end
    end
    private_class_method :observe_shell
  end
end
