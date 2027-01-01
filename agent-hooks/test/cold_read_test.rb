require "json"
require "minitest/autorun"
require "mutant/minitest/coverage"
require "tmpdir"
require_relative "../lib/agent_hooks/cold_read"

module AgentHooks
  class ColdReadTest < Minitest::Test
    cover "AgentHooks::ColdRead*"

    CLAUDE = File.expand_path("support/claude", __dir__)
    DESCRIPTION = "The importer skips bad rows instead of stopping.\n"
    REPORT = {
      "cut" => [
        {
          "quote" => "I checked this by running",
          "reason" => "how the author checked"
        }
      ],
      "history" => [],
      "unclear" => [],
      "shape" => [
        {
          "quote" => "The calculation counts the jobs",
          "reason" => "a worked example of one run"
        }
      ],
      "kept" => 3,
      "total" => 4,
      "comparison_required" => true,
      "replay" => {
        "input" => "a file with one bad row",
        "before" => "the import stops",
        "after" => "the import skips the row",
        "cause" => ""
      },
      "problem" => "One bad row stops an import.",
      "change" => "The importer skips bad rows."
    }.freeze
    BROKEN_REPORTS = {
      "a report that is a list" => [],
      "a missing list" => REPORT.except("cut"),
      "a list that is text" => REPORT.merge("unclear" => "none"),
      "a finding that is text" => REPORT.merge("history" => ["a saved file"]),
      "a finding that is a list" =>
        REPORT.merge("shape" => [["The calculation counts", "a table"]]),
      "a finding without a quote" =>
        REPORT.merge("cut" => [{ "reason" => "restates the diff" }]),
      "a finding without a reason" =>
        REPORT.merge("shape" => [{ "quote" => "The calculation counts" }]),
      "a count written as text" => REPORT.merge("kept" => "3"),
      "a missing total" => REPORT.except("total"),
      "a comparison answered in words" =>
        REPORT.merge("comparison_required" => "yes"),
      "a missing comparison answer" => REPORT.except("comparison_required"),
      "a missing replay" => REPORT.except("replay"),
      "a replay that is text" => REPORT.merge("replay" => "a bad row"),
      "a replay without its cause" =>
        REPORT.merge("replay" => REPORT["replay"].except("cause")),
      "a replay input given as a number" =>
        REPORT.merge("replay" => REPORT["replay"].merge("input" => 3)),
      "a missing problem" => REPORT.except("problem"),
      "a change that is a list" => REPORT.merge("change" => [])
    }.freeze

    %w[pi codex].each do |reader|
      define_method("test_#{reader}_reads_without_the_authors_session") do
        read(
          JSON.generate(REPORT),
          reader: reader,
          model: "test-model"
        ) do |result, home, description, args|
          assert_equal 0, result.first
          assert_includes result[1], "KEEP 3 of 4"
          assert_includes args, "test-model"
          assert_includes args,
                          reader == "pi" ? "--no-context-files" : "--ephemeral"
          assert_includes args.last, DESCRIPTION
          assert_equal reader, last_record(home).fetch("reader")
          assert ColdRead.read?(home, description)
        end
      end
    end

    {
      "reader" => %w[pi sonnet],
      "model" => %w[claude opus]
    }.each do |change, (reader, model)|
      define_method("test_switching_the_#{change}_requires_a_fresh_report") do
        read(response(REPORT)) do |_, home, description|
          reader_fails
          result =
            ColdRead.run(
              description,
              home,
              executable: CLAUDE,
              reader: reader,
              model: model
            )

          assert_equal 1, result.first
        end
      end
    end

    def test_a_complete_report_counts_the_read
      read(response(REPORT)) do |result, home, description|
        assert_equal 0, result.first
        assert ColdRead.read?(home, description)
      end
    end

    def test_a_review_without_findings_counts
      report =
        REPORT.merge(
          "cut" => [],
          "shape" => [],
          "kept" => 1,
          "total" => 1,
          "comparison_required" => false
        )

      read(response(report)) do |result, home, description|
        assert_equal 0, result.first
        assert ColdRead.read?(home, description)
      end
    end

    def test_a_reader_that_did_not_review_the_description_does_not_count
      report =
        REPORT.merge(
          "cut" => [],
          "shape" => [],
          "kept" => 0,
          "total" => 0,
          "comparison_required" => false,
          "problem" => "Not reviewed: no description was supplied.",
          "change" => "Unknown until the description is sent."
        )

      read(response(report)) do |result, home, description|
        assert_equal unusable, result
        refute ColdRead.read?(home, description)
      end
    end

    def test_a_report_saved_before_skipped_reviews_were_rejected_does_not_count
      Dir.mktmpdir do |directory|
        home = File.realpath(directory)
        description = "#{home}/mr-description.md"
        legacy = "#{home}/.local/state/agent-guard/cold-read#{description}"
        FileUtils.mkdir_p(File.dirname(legacy))
        File.write(description, DESCRIPTION)
        FileUtils.cp(description, legacy)
        File.write("#{legacy}.report", "old-signature\nKEEP 0 of 0 sentences\n")

        refute ColdRead.read?(home, description)
      end
    end

    def test_editing_the_description_after_the_read_needs_another_read
      read(response(REPORT)) do |_, home, description|
        File.write(description, "The importer stops at bad rows.\n")

        refute ColdRead.read?(home, description)
      end
    end

    def test_rereading_an_unchanged_description_returns_the_saved_report
      read(response(REPORT)) do |first, home, description|
        reader_fails

        assert_equal first,
                     ColdRead.run(
                       description,
                       home,
                       executable: CLAUDE,
                       session: "session-2"
                     )
        assert_equal(
          {
            "session" => "session-2",
            "outcome" => "cached",
            "duration_ms" => 0
          },
          JSON.parse(
            File.readlines(
              "#{home}/.local/state/agent-guard/cold-reads.jsonl"
            ).last
          ).slice("session", "outcome", "duration_ms")
        )
      end
    end

    def test_rereading_an_edited_description_asks_the_reader_again
      read(response(REPORT)) do |_, home, description|
        File.write(description, "The importer stops at bad rows.\n")
        reader_fails

        assert_equal 1,
                     ColdRead.run(description, home, executable: CLAUDE).first
      end
    end

    def test_a_read_saved_without_its_report_asks_the_reader_again
      read(response(REPORT)) do |_, home, description|
        File.delete("#{ColdRead.copy(home, description)}.report")
        reader_fails

        assert_equal 1,
                     ColdRead.run(description, home, executable: CLAUDE).first
      end
    end

    def test_a_read_through_a_linked_directory_counts_for_the_real_path
      read(response(REPORT)) do |_, home, description|
        link = "#{File.dirname(home)}/link"
        File.symlink(File.dirname(description), link)

        assert ColdRead.read?(home, "#{link}/mr-description.md")
      end
    end

    def test_a_read_does_not_cover_the_same_text_in_another_file
      read(response(REPORT)) do |_, home, description|
        other = "#{File.dirname(description)}/other-description.md"
        File.write(other, DESCRIPTION)

        refute ColdRead.read?(home, other)
      end
    end

    def test_the_report_reads_as_plain_text
      read(response(REPORT)) do |result, _, _|
        assert_equal [0, <<~REPORT, ""], result
          CUT:
            "I checked this by running" how the author checked
          HISTORY:
            (none)
          UNCLEAR:
            (none)
          SHAPE:
            "The calculation counts the jobs" a worked example of one run
          KEEP 3 of 4 sentences
          REPLAY: input a file with one bad row; before the import stops; after the import skips the row; cause MISSING
          PROBLEM: One bad row stops an import.
          CHANGE: The importer skips bad rows.
        REPORT
      end
    end

    def test_a_description_without_a_comparison_needs_no_replay
      report = REPORT.merge("comparison_required" => false)

      read(response(report)) do |result, home, _|
        assert_includes result[1], "REPLAY: NOT NEEDED\n"
        assert_equal false, last_record(home).fetch("comparison_required")
      end
    end

    def test_a_completed_read_records_how_many_findings_it_made
      read(response(REPORT)) do |_, home, description|
        assert_equal(
          {
            "session" => "session-1",
            "reader" => "claude",
            "model" => "sonnet",
            "file" => description,
            "outcome" => "ok",
            "cut" => 1,
            "history" => 0,
            "unclear" => 0,
            "shape" => 1,
            "kept" => 3,
            "total" => 4,
            "comparison_required" => true,
            "replay_empty" => ["cause"]
          },
          last_record(home)
        )
      end
    end

    def test_a_failed_reader_is_recorded_as_failed
      read("", status: 1) do |_, home, description|
        assert_equal(
          {
            "session" => "session-1",
            "reader" => "claude",
            "model" => "sonnet",
            "file" => description,
            "outcome" => "reader_failed"
          },
          last_record(home)
        )
      end
    end

    def test_a_read_outside_claude_code_records_no_session
      read(response(REPORT)) do |_, home, description|
        ColdRead.run(description, home, executable: CLAUDE)

        assert_nil last_record(home).fetch("session")
      end
    end

    def test_a_read_through_a_linked_directory_records_the_real_path
      read(response(REPORT)) do |_, home, description|
        link = "#{File.dirname(home)}/link"
        File.symlink(File.dirname(description), link)
        ColdRead.run("#{link}/mr-description.md", home, executable: CLAUDE)

        assert_equal description, last_record(home).fetch("file")
      end
    end

    def test_a_malformed_report_is_recorded_as_invalid
      read(response(REPORT.except("replay"))) do |_, home, _|
        assert_equal "invalid_report", last_record(home).fetch("outcome")
      end
    end

    def test_each_read_adds_a_record_with_its_time
      read(response(REPORT)) do |_, home, description|
        File.write(description, "The importer stops at bad rows.\n")
        before = Time.now.tv_sec
        ColdRead.run(description, home, executable: CLAUDE)
        lines =
          File.readlines("#{home}/.local/state/agent-guard/cold-reads.jsonl")
        record = JSON.parse(lines.last)

        assert_equal 2, lines.length
        assert_includes before..Time.now.tv_sec, record.fetch("at")
        assert_includes 0..5000, record.fetch("duration_ms")
      end
    end

    def test_the_reader_sees_the_description_alone
      read(response(REPORT)) do |_, _, _, invocation|
        assert_equal [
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
                       JSON.generate(ColdRead::SCHEMA),
                       "--system-prompt",
                       ColdRead::PROMPT,
                       DESCRIPTION
                     ],
                     invocation
      end
    end

    def test_a_failed_reader_does_not_count
      read("", status: 1) do |result, home, description|
        assert_equal [
                       1,
                       "",
                       "mr-cold-read: the reader failed; the read does not count\n"
                     ],
                     result
        refute ColdRead.read?(home, description)
      end
    end

    def test_an_error_response_does_not_count
      read(response(REPORT, is_error: true)) do |result, home, description|
        assert_equal unusable, result
        refute ColdRead.read?(home, description)
      end
    end

    BROKEN_REPORTS.each do |example, report|
      define_method("test_#{example.tr(" ", "_")}_does_not_count_as_a_read") do
        read(response(report)) do |result, home, description|
          assert_equal unusable, result
          refute ColdRead.read?(home, description)
        end
      end
    end

    def test_a_response_that_does_not_say_whether_it_failed_does_not_count
      read(JSON.generate("structured_output" => REPORT)) do |result, _, _|
        assert_equal unusable, result
      end
    end

    def test_a_response_without_a_report_does_not_count
      read(JSON.generate("is_error" => false)) do |result, _, _|
        assert_equal unusable, result
      end
    end

    def test_text_instead_of_a_report_does_not_count
      read("CUT: nothing\n") do |result, home, description|
        assert_equal unusable, result
        refute ColdRead.read?(home, description)
      end
    end

    def test_an_empty_description_is_not_sent
      Dir.mktmpdir do |directory|
        description = "#{directory}/mr-description.md"
        File.write(description, "")

        assert_equal not_sent(description),
                     ColdRead.run(description, directory, executable: "false")
      end
    end

    def test_a_missing_description_is_not_sent
      Dir.mktmpdir do |directory|
        description = "#{directory}/mr-description.md"

        assert_equal not_sent(description),
                     ColdRead.run(description, directory, executable: "false")
      end
    end

    private

    def unusable
      [
        1,
        "",
        "mr-cold-read: the reader returned no valid report; the read does not count\n"
      ]
    end

    def last_record(home)
      JSON.parse(
        File.readlines("#{home}/.local/state/agent-guard/cold-reads.jsonl").last
      ).except("at", "duration_ms")
    end

    def not_sent(description)
      [1, "", "mr-cold-read: #{description} is missing or empty\n"]
    end

    def reader_fails
      ENV["CLAUDE_STATUS"] = "1"
    end

    def response(report, is_error: false)
      JSON.generate("is_error" => is_error, "structured_output" => report)
    end

    def read(output, status: 0, reader: "claude", model: "sonnet")
      Dir.mktmpdir do |directory|
        directory = File.realpath(directory)
        description = "#{directory}/mr-description.md"
        File.write(description, DESCRIPTION)
        File.write("#{directory}/response", output)
        ENV["CLAUDE_INVOCATION"] = "#{directory}/invocation"
        ENV["CLAUDE_RESPONSE"] = "#{directory}/response"
        ENV["CLAUDE_STATUS"] = status.to_s
        result =
          ColdRead.run(
            description,
            "#{directory}/home",
            executable: CLAUDE,
            reader: reader,
            model: model,
            session: "session-1"
          )
        yield(
          result,
          "#{directory}/home",
          description,
          File.read("#{directory}/invocation").split("\0", -1)
        )
      end
    end
  end
end
