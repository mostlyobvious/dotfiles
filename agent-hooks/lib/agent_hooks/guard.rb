require_relative "cold_read"
require_relative "guard/facts"
require_relative "guard/shell_command"
require_relative "guard/git_repository"
require_relative "guard/policies"

module AgentHooks
  module Guard
    MR_REMINDER =
      "If the pushed branch has an open MR, compare its description with the new diff and propose an update when they disagree (merge-request skill)."
    REVIEW_REMINDER =
      "Run the change-writing Review Pass on mr-description.md, then mr-cold-read on it, before presenting it for approval."
    CHANGE_WRITING_LOADED =
      "The change-writing skill below loads with this skill and counts as invoked; apply it. Base directory for this skill: "

    def self.run(event, home)
      session = event["session_id"]
      case event.fetch("hook_event_name")
      when "SessionEnd"
        Facts.forget(home, session)
        [0, "", nil]
      when "PostCompact"
        Facts.update(home, session) { |facts| Facts.compact(facts) }
        [0, "", nil]
      when "UserPromptSubmit"
        prompt = event.fetch("prompt")
        if Facts.update(home, session) { |facts| Facts.prompt(facts, prompt) }
          log(home, { "session" => session, "reply" => prompt })
        end
        [0, "", nil]
      when "PostToolUse"
        skill = change_writing_skill(event, home)
        command = event.fetch("tool_input")["command"]
        commands = command ? ShellCommand.parse(command).commands : []
        Facts.update(home, session) do |facts|
          Facts.observe(facts, event, commands)
          Facts.change_writing(facts) if skill
        end
        [0, "", skill ? reminder_output(skill) : reminder(event, commands)]
      else
        command = event.fetch("tool_input")["command"]
        context =
          Context.new(
            event: event,
            home: home,
            command: command,
            cwd: event.fetch("cwd"),
            repository: GitRepository.current(event.fetch("cwd")),
            program:
              ShellCommand.parse(command, cwd: event.fetch("cwd"), home: home)
          )
        decision =
          Facts.update(home, session) do |facts|
            context.facts = facts
            Policies
              .evaluate(context)
              .tap { |result| Facts.block(facts) if result.status == 2 }
          end
        log_block(home, event, decision) if session && decision.status == 2
        [decision.status, decision.message, decision.output]
      end
    end

    def self.log_block(home, event, decision)
      log(
        home,
        {
          "session" => event.fetch("session_id"),
          "tool" => event["tool_name"],
          "cwd" => event.fetch("cwd"),
          "policy" => decision.policy,
          "input" => event.fetch("tool_input"),
          "message" => decision.message
        }
      )
    end

    def self.log(home, record)
      File.write(
        "#{home}/.local/state/agent-guard/blocks.jsonl",
        "#{JSON.generate({ "at" => Time.now.tv_sec }.merge(record))}\n",
        mode: "a"
      )
    end

    def self.reminder(event, commands)
      if commands.any? { |invocation| invocation.git_subcommand == "push" }
        return reminder_output(MR_REMINDER)
      end

      path = event.fetch("tool_input")["file_path"]
      if path && File.basename(path) == "mr-description.md"
        reminder_output(REVIEW_REMINDER)
      end
    end

    def self.change_writing_skill(event, home)
      return unless event["tool_name"] == "Skill"
      unless %w[commit merge-request].include?(
               event.fetch("tool_input")["skill"]
             )
        return
      end

      directory = "#{home}/.claude/skills/change-writing"
      return unless File.file?("#{directory}/SKILL.md")

      "#{CHANGE_WRITING_LOADED}#{directory}\n\n#{File.read("#{directory}/SKILL.md")}"
    end

    def self.reminder_output(message)
      {
        "hookSpecificOutput" => {
          "hookEventName" => "PostToolUse",
          "additionalContext" => message
        }
      }
    end

    private_class_method :log_block,
                         :log,
                         :reminder,
                         :change_writing_skill,
                         :reminder_output
    private_constant :MR_REMINDER, :REVIEW_REMINDER, :CHANGE_WRITING_LOADED
  end
end
