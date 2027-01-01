require_relative "cold_read"
require_relative "shell_command"
require_relative "guard/facts"
require_relative "git_repository"
require_relative "worktree/path"
require_relative "guard/policies"

module AgentHooks
  module Guard
    MR_REMINDER =
      "If the pushed branch has an open MR, compare its description with the new diff and propose an update when they disagree (merge-request skill)."
    CHANGE_WRITING_LOADED =
      "The change-writing skill below loads with this skill and counts as invoked; apply it. Base directory for this skill: "
    BACKGROUND_MESSAGE = /\A<(?:task-notification|agent-message)\b/

    def self.run(event, home, lint: nil)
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
        return 0, "", nil if BACKGROUND_MESSAGE.match?(prompt)

        if Facts.update(home, session) { |facts| Facts.prompt(facts, prompt) }
          log(home, { "session" => session, "reply" => prompt })
        end
        [0, "", nil]
      when "PostToolUseFailure"
        command = event.fetch("tool_input")["command"]
        Facts.update(home, session) { |facts| Facts.spend(facts, command) }
        [0, "", nil]
      when "PostToolUse"
        skill = change_writing_skill(event, home)
        command = event.fetch("tool_input")["command"]
        commands =
          ShellCommand.parse(command, cwd: event["cwd"], home: home).commands
        commands = [] if event["host"] == "codex" && event["success"] == false
        Facts.update(home, session) do |facts|
          Facts.spend(facts, command)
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
            program:
              ShellCommand.parse(command, cwd: event.fetch("cwd"), home: home),
            lint: lint,
            approvals: []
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
          "harness" => event.fetch("host", "claude"),
          "tool" => event["tool_name"],
          "cwd" => event.fetch("cwd"),
          "policy" => decision.policy,
          "input" => event.fetch("tool_input"),
          "message" => decision.message
        }.merge(event.slice("model"))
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

      input = event.fetch("tool_input")
      paths = input.fetch("file_paths") { [input["file_path"]].compact }
      reminders =
        paths
          .select { |path| Facts.description?(path) }
          .map do |path|
            "Run the change-writing Review Pass on #{path}, then mr-cold-read on it, before presenting it for approval."
          end
      reminder_output(reminders.join("\n")) unless reminders.empty?
    end

    def self.change_writing_skill(event, home)
      return unless event["tool_name"] == "Skill"
      unless %w[commit merge-request].include?(
               event.fetch("tool_input")["skill"]
             )
        return
      end

      directory = "#{home}/.agents/skills/change-writing"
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
    private_constant :MR_REMINDER, :CHANGE_WRITING_LOADED, :BACKGROUND_MESSAGE
  end
end
