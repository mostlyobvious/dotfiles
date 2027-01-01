require "digest"
require "tmpdir"
require "fileutils"
require "json"
require "open3"

module AgentHooks
  module ColdRead
    CLAUDE = "claude"
    LISTS = %w[cut history unclear shape].freeze
    FINDING = %w[quote reason].freeze
    REPLAY = %w[input before after cause].freeze
    FIELDS = {
      "kept" => Integer,
      "total" => Integer,
      "problem" => String,
      "change" => String
    }.freeze
    PROMPT = <<~PROMPT.freeze
      You are the reviewer who receives this merge request description. You know the repository conventions and common tools, but you have not worked in this feature area. You have not seen the diff, the branch, or any of the work behind it, and you have ten minutes.

      Report four lists, tersely. For each finding, quote the first six words of the sentence or table row you name, and give the reason in one line. Leave a list empty when nothing in the text earns a place on it; a tight description can have four empty lists.

      cut: sentences and table rows you could delete without losing what you need to decide whether to approve, or what an operator needs to act. Detail the diff shows, how the author checked something, a fact stated twice, and background a reviewer of this codebase already has all count.

      history: phrases that point at the work of the author, not at the change: an earlier run, a saved file, a comparison made on some date, a step tried and dropped. Say what the reader cannot know.

      unclear: passages you read twice or could not follow. Say what you could not tell, such as which side is wrong, what a number is counted over, or whether something is asked of you.

      shape: explanations that make you mentally simulate values, calculations, paths, states, or before/after behaviour. Name the worked example, table, or diagram that would make each passage understandable in one pass. Do not ask for a visual when one input and output are already obvious.

      kept and total: how many sentences you would keep, out of how many. Set total to 0 only if you did not review the description. A reviewed description has a positive total even when there are no findings.

      comparison_required: whether the description compares behaviour before and after the change. When it does, fill replay with one concrete input, its result before, its result after, and the cause, leaving empty each part the description does not establish. When it does not, leave replay fields empty.

      problem and change: one sentence each, the problem this merge request solves and what it changes, from the text alone. A summary the author would not recognise tells them the opening fails.

      Do not rewrite the description.
    PROMPT
    TEXT = { "type" => "string" }.freeze
    FINDINGS = {
      "type" => "array",
      "items" => {
        "type" => "object",
        "additionalProperties" => false,
        "properties" => {
          "quote" => TEXT,
          "reason" => TEXT
        },
        "required" => FINDING
      }
    }.freeze
    SCHEMA = {
      "type" => "object",
      "additionalProperties" => false,
      "properties" => {
        "cut" => FINDINGS,
        "history" => FINDINGS,
        "unclear" => FINDINGS,
        "shape" => FINDINGS,
        "kept" => {
          "type" => "integer"
        },
        "total" => {
          "type" => "integer"
        },
        "comparison_required" => {
          "type" => "boolean"
        },
        "replay" => {
          "type" => "object",
          "additionalProperties" => false,
          "properties" => {
            "input" => TEXT,
            "before" => TEXT,
            "after" => TEXT,
            "cause" => TEXT
          },
          "required" => REPLAY
        },
        "problem" => TEXT,
        "change" => TEXT
      },
      "required" =>
        LISTS + %w[kept total comparison_required replay problem change]
    }.freeze

    def self.invoke(reader, model, executable, text)
      schema = JSON.generate(SCHEMA)
      Dir.mktmpdir("mr-cold-read") do |dir|
        input = text
        args =
          case reader
          when "claude"
            [
              "-p",
              "--model",
              model,
              "--tools",
              "",
              "--no-session-persistence",
              "--disable-slash-commands",
              "--setting-sources",
              "",
              "--output-format",
              "json",
              "--json-schema",
              schema,
              "--system-prompt",
              PROMPT
            ]
          when "pi"
            [
              "--print",
              "--model",
              model,
              "--no-session",
              "--no-tools",
              "--no-extensions",
              "--no-mcp",
              "--no-skills",
              "--no-context-files",
              "--no-prompt-templates",
              "--system-prompt",
              "#{PROMPT}\nReturn only JSON matching this schema:\n#{schema}"
            ]
          when "codex"
            File.write("#{dir}/schema.json", schema)
            input = "#{PROMPT}\n\nMerge request description:\n#{text}"
            [
              "exec",
              "--model",
              model,
              "--ephemeral",
              "--skip-git-repo-check",
              "--ignore-user-config",
              "--no-read-memories",
              "--no-subagents",
              "--sandbox",
              "read-only",
              "--web-search",
              "disabled",
              "--disable",
              "shell_tool",
              "--disable",
              "apps",
              "--disable",
              "plugins",
              "-c",
              "project_doc_max_bytes=0",
              "--output-schema",
              "#{dir}/schema.json",
              "-"
            ]
          end
        output, _, status =
          Open3.capture3(executable, *args, chdir: dir, stdin_data: input)
        return "reader_failed", nil unless status.success?
        report = parse(output, reader)
        return report ? "ok" : "invalid_report", report
      end
    rescue Errno::ENOENT
      ["reader_failed", nil]
    end

    def self.run(
      file,
      home,
      reader: "claude",
      model: "sonnet",
      executable: nil,
      harness: nil,
      session: nil
    )
      unless %w[claude pi codex].include?(reader) && model && !model.empty?
        return [
          64,
          "",
          "mr-cold-read: set MR_COLD_READ_READER to claude:<model>, pi:<model> or codex:<model>\n"
        ]
      end
      executable ||= reader == "claude" ? CLAUDE : reader
      unless File.file?(file) && !File.zero?(file)
        return 1, "", "mr-cold-read: #{file} is missing or empty\n"
      end

      text = File.read(file)
      saved = "#{copy(home, file)}.report"
      key =
        Digest::SHA256.hexdigest(
          JSON.generate([reader, model, PROMPT, SCHEMA, text])
        )
      identity = { "reader" => reader, "model" => model, "session" => session }
      identity["harness"] = harness if harness
      if read?(home, file) && File.file?(saved)
        signature, _, rendered = File.read(saved).partition("\n")
        if signature == key && !rendered.empty?
          record(home, file, identity, "cached", nil, 0)
          return 0, rendered, ""
        end
      end

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      outcome, report = invoke(reader, model, executable, text)
      record(
        home,
        file,
        identity,
        outcome,
        report,
        Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - started
      )

      if outcome == "reader_failed"
        return [
          1,
          "",
          "mr-cold-read: the reader failed; the read does not count\n"
        ]
      end

      unless report
        return [
          1,
          "",
          "mr-cold-read: the reader returned no valid report; the read does not count\n"
        ]
      end

      copy = copy(home, file)
      FileUtils.mkdir_p(File.dirname(copy))
      File.write(copy, text)
      rendered = render(report)
      File.write(saved, "#{key}\n#{rendered}")
      [0, rendered, ""]
    end

    def self.record(home, file, identity, outcome, report, duration)
      entry = {
        "at" => Time.now.tv_sec,
        **identity,
        "file" => File.realpath(file),
        "outcome" => outcome,
        "duration_ms" => duration
      }
      if report
        LISTS.each { |name| entry[name] = report.fetch(name).length }
        entry["kept"] = report.fetch("kept")
        entry["total"] = report.fetch("total")
        entry["comparison_required"] = report.fetch("comparison_required")
        entry["replay_empty"] = REPLAY.select do |part|
          report.fetch("replay").fetch(part).empty?
        end
      end
      directory = "#{home}/.local/state/agent-guard"
      FileUtils.mkdir_p(directory)
      File.write(
        "#{directory}/cold-reads.jsonl",
        "#{JSON.generate(entry)}\n",
        mode: "a"
      )
    end

    def self.read?(home, file)
      copy = copy(home, file)
      File.file?(copy) && File.read(copy) == File.read(file)
    end

    def self.copy(home, file)
      "#{home}/.local/state/agent-guard/cold-read-v2#{File.realpath(file)}"
    end

    def self.parse(output, reader)
      response = JSON.parse(output)
      if reader == "claude"
        return unless response.is_a?(Hash) && response["is_error"] == false
        response = response["structured_output"]
      end
      response if valid?(response)
    rescue JSON::ParserError
      nil
    end

    def self.valid?(report)
      report.instance_of?(Hash) &&
        LISTS.all? { |name| findings?(report[name]) } &&
        FIELDS.all? { |name, type| report[name].instance_of?(type) } &&
        report["total"] > 0 &&
        [true, false].include?(report["comparison_required"]) &&
        texts?(report["replay"], REPLAY)
    end

    def self.findings?(list)
      list.instance_of?(Array) &&
        list.all? { |finding| texts?(finding, FINDING) }
    end

    def self.texts?(object, names)
      object.instance_of?(Hash) &&
        names.all? { |name| object[name].instance_of?(String) }
    end

    def self.render(report)
      lines = []
      LISTS.each do |name|
        findings = report.fetch(name)
        lines << "#{name.upcase}:"
        lines << "  (none)" if findings.empty?
        findings.each do |finding|
          lines << "  \"#{finding.fetch("quote")}\" #{finding.fetch("reason")}"
        end
      end
      lines << "KEEP #{report.fetch("kept")} of #{report.fetch("total")} sentences"
      lines << "REPLAY: #{replay(report)}"
      lines << "PROBLEM: #{report.fetch("problem")}"
      lines << "CHANGE: #{report.fetch("change")}"
      lines.join("\n") + "\n"
    end

    def self.replay(report)
      return "NOT NEEDED" unless report.fetch("comparison_required")

      replay = report.fetch("replay")
      REPLAY
        .map do |part|
          value = replay.fetch(part)
          "#{part} #{value.empty? ? "MISSING" : value}"
        end
        .join("; ")
    end
  end
end
