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

      kept and total: how many sentences you would keep, out of how many.

      comparison_required: whether the description compares behaviour before and after the change. When it does, fill replay with one concrete input, its result before, its result after, and the cause, leaving empty each part the description does not establish. When it does not, leave replay fields empty.

      problem and change: one sentence each, the problem this merge request solves and what it changes, from the text alone. A summary the author would not recognise tells them the opening fails.

      Do not rewrite the description.
    PROMPT
    TEXT = { "type" => "string" }.freeze
    FINDINGS = {
      "type" => "array",
      "items" => {
        "type" => "object",
        "properties" => {
          "quote" => TEXT,
          "reason" => TEXT
        },
        "required" => FINDING
      }
    }.freeze
    SCHEMA = {
      "type" => "object",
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

    def self.run(file, home, claude:, session: nil)
      unless File.file?(file) && !File.zero?(file)
        return 1, "", "mr-cold-read: #{file} is missing or empty\n"
      end

      saved = "#{copy(home, file)}.report"
      if read?(home, file) && File.file?(saved)
        record(home, file, session, "cached", nil, 0)
        return 0, File.read(saved), ""
      end

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      text = File.read(file)
      output, _, status =
        Open3.capture3(
          claude,
          "-p",
          "--model",
          "sonnet",
          "--tools",
          "",
          "--no-session-persistence",
          "--disable-slash-commands",
          "--setting-sources",
          "",
          "--output-format",
          "json",
          "--json-schema",
          JSON.generate(SCHEMA),
          "--system-prompt",
          PROMPT,
          stdin_data: text
        )
      report = parse(output)
      outcome =
        if !status.success?
          "reader_failed"
        elsif report
          "ok"
        else
          "invalid_report"
        end
      record(
        home,
        file,
        session,
        outcome,
        report,
        Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - started
      )

      unless status.success?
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
      File.write(saved, render(report))
      [0, File.read(saved), ""]
    end

    def self.record(home, file, session, outcome, report, duration)
      entry = {
        "at" => Time.now.tv_sec,
        "session" => session,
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
      "#{home}/.local/state/agent-guard/cold-read#{File.realpath(file)}"
    end

    def self.parse(output)
      response = JSON.parse(output)
      report = response["structured_output"]
      report if response["is_error"] == false && valid?(report)
    rescue JSON::ParserError
      nil
    end

    def self.valid?(report)
      report.instance_of?(Hash) &&
        LISTS.all? { |name| findings?(report[name]) } &&
        FIELDS.all? { |name, type| report[name].instance_of?(type) } &&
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
