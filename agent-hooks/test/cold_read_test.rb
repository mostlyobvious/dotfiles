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

    def test_a_complete_report_counts_the_read
      read(response(REPORT)) do |result, home, description|
        assert_equal 0, result.first
        assert ColdRead.read?(home, description)
      end
    end

    def test_editing_the_description_after_the_read_needs_another_read
      read(response(REPORT)) do |_, home, description|
        File.write(description, "The importer stops at bad rows.\n")

        refute ColdRead.read?(home, description)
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

      read(response(report)) do |result, _, _|
        assert_includes result[1], "REPLAY: NOT NEEDED\n"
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

    def test_a_malformed_report_does_not_count
      BROKEN_REPORTS.each do |example, report|
        read(response(report)) do |result, home, description|
          assert_equal unusable, result, example
          refute ColdRead.read?(home, description), example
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
                     ColdRead.run(description, directory, claude: "false")
      end
    end

    def test_a_missing_description_is_not_sent
      Dir.mktmpdir do |directory|
        description = "#{directory}/mr-description.md"

        assert_equal not_sent(description),
                     ColdRead.run(description, directory, claude: "false")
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

    def not_sent(description)
      [1, "", "mr-cold-read: #{description} is missing or empty\n"]
    end

    def response(report, is_error: false)
      JSON.generate("is_error" => is_error, "structured_output" => report)
    end

    def read(output, status: 0)
      Dir.mktmpdir do |directory|
        directory = File.realpath(directory)
        description = "#{directory}/mr-description.md"
        File.write(description, DESCRIPTION)
        File.write("#{directory}/response", output)
        ENV["CLAUDE_INVOCATION"] = "#{directory}/invocation"
        ENV["CLAUDE_RESPONSE"] = "#{directory}/response"
        ENV["CLAUDE_STATUS"] = status.to_s

        result = ColdRead.run(description, "#{directory}/home", claude: CLAUDE)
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
