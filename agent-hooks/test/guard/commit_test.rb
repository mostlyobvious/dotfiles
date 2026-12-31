require_relative "../support/guard_helpers"

module AgentHooks
  class CommitPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Commit*"
    cover "AgentHooks::Guard::Policies.written_commit?"
    cover "AgentHooks::Guard::Policies.gives_message?"

    def test_commit_message_comes_from_a_file
      assert_equal [2, COMMIT_FILE_MESSAGE],
                   call("git commit -m ready", skills: true)
    end

    def test_well_formed_commit_message_is_allowed
      with_commit_message(
        "Document hook policy\n\nExplain why it changes.\n"
      ) do |path|
        assert_equal [0, ""], call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_message_path_can_be_relative_to_the_working_directory
      Dir.mktmpdir do |directory|
        File.write("#{directory}/message", "Document hook policy\n")

        assert_equal [0, ""],
                     call("git commit -F message", cwd: directory, skills: true)
      end
    end

    {
      "the directory entered before the commit" =>
        "cd drafts && git commit -F message",
      "the directory given to git" => "git -C drafts commit -F message"
    }.each do |place, command|
      define_method(
        "test_commit_message_path_can_be_relative_to_#{place.tr(" ", "_")}"
      ) do
        Dir.mktmpdir do |directory|
          FileUtils.mkdir_p("#{directory}/drafts")
          File.write("#{directory}/drafts/message", "document hook policy\n")

          assert_equal commit_format(
                         "the subject does not start with a capital letter"
                       ),
                       call(command, cwd: directory, skills: true)
        end
      end
    end

    def test_commit_message_cannot_come_from_standard_input
      assert_equal [2, COMMIT_FILE_MESSAGE],
                   call("git commit -F -", skills: true)
    end

    def test_commit_message_file_named_by_a_variable_must_be_literal
      assert_equal [2, unchecked_message("$S/message")],
                   call("S=/tmp; git commit -F $S/message", skills: true)
    end

    def test_commit_message_file_written_in_the_same_command_comes_first
      Dir.mktmpdir("commit-draft", "/tmp") do |directory|
        path = "#{directory}/message"

        assert_equal [2, unchecked_message(path)],
                     call(
                       "printf 'Ready\\n' > #{path} && git commit -F #{path}",
                       skills: true
                     )
      end
    end

    def test_commit_message_flag_can_close_a_group_of_short_options
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""], call("git commit -qF #{path}", skills: true)
      end
    end

    def test_commit_message_file_can_use_the_long_option
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""], call("git commit --file #{path}", skills: true)
      end
    end

    def test_commit_message_file_can_join_the_long_option
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""], call("git commit --file=#{path}", skills: true)
      end
    end

    def test_commit_message_flag_requires_a_path
      assert_equal [2, COMMIT_FILE_MESSAGE], call("git commit -F", skills: true)
    end

    def test_commit_message_flag_can_follow_other_options
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call("git commit --allow-empty -F #{path}", skills: true)
      end
    end

    def test_empty_commit_message_is_rejected
      with_commit_message("") do |path|
        assert_equal commit_format("the message is empty"),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_message_accepts_length_boundaries
      with_commit_message("A#{"b" * 49}\n\n#{"c" * 72}\n") do |path|
        assert_equal [0, ""], call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_in_a_command_chain_uses_its_message_file
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call("git status && git commit -F #{path}", skills: true)
      end
    end

    def test_every_commit_in_a_command_chain_has_its_message_checked
      with_commit_message("Document hook policy\n") do |good|
        with_commit_message("document hook policy\n") do |bad|
          assert_equal commit_format(
                         "the subject does not start with a capital letter"
                       ),
                       call(
                         "git commit -F #{good} && git commit -F #{bad}",
                         skills: true
                       )
        end
      end
    end

    def test_commit_subject_starts_with_a_capital
      with_commit_message("document hook policy\n") do |path|
        assert_equal commit_format(
                       "the subject does not start with a capital letter"
                     ),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_subject_has_at_most_fifty_characters
      with_commit_message("A" * 51) do |path|
        assert_equal commit_format(
                       "the subject has 51 characters (at most 50)"
                     ),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_subject_has_no_trailing_period
      with_commit_message("Document hook policy.\n") do |path|
        assert_equal commit_format("the subject ends with a period"),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_body_follows_a_blank_line
      with_commit_message(
        "Document hook policy\nExplain why it changes.\n"
      ) do |path|
        assert_equal commit_format("line 2 is not blank"),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_commit_body_lines_have_at_most_seventy_two_characters
      with_commit_message("Document hook policy\n\n#{"A" * 73}\n") do |path|
        assert_equal commit_format("line 3 has 73 characters (at most 72)"),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_every_commit_body_line_has_at_most_seventy_two_characters
      message = "Document hook policy\n\nShort line\n#{"A" * 73}\n"
      with_commit_message(message) do |path|
        assert_equal commit_format("line 4 has 73 characters (at most 72)"),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_long_url_is_allowed_on_its_own_line
      url = "https://example.com/#{"a" * 80}"
      with_commit_message("Document hook policy\n\n#{url}\n") do |path|
        assert_equal [0, ""], call("git commit -F #{path}", skills: true)
      end
    end

    def test_long_url_is_rewrapped_onto_its_own_line
      url = "https://example.com/#{"a" * 80}"
      assert_rewrapped "Document hook policy\n\nSource: #{url}\n",
                       "Document hook policy\n\nSource:\n#{url}\n"
    end

    def test_long_paragraph_is_rewrapped_through_its_last_line
      assert_rewrapped <<~BEFORE, <<~AFTER
        Document hook policy

        The guard checks every commit message before the command runs, and it counts
        the characters. Agents cannot count them.

        Short paragraphs
        keep their lines.
      BEFORE
        Document hook policy

        The guard checks every commit message before the command runs, and it
        counts the characters. Agents cannot count them.

        Short paragraphs
        keep their lines.
      AFTER
    end

    def test_long_bullet_keeps_its_hanging_indent
      assert_rewrapped <<~BEFORE, <<~AFTER
        Document hook policy

        * The guard checks every commit message before the command runs, and it counts
          the characters.
        * Short bullet
        1. The guard checks every commit message before the command runs, and it counts.
      BEFORE
        Document hook policy

        * The guard checks every commit message before the command runs, and it
          counts the characters.
        * Short bullet
        1. The guard checks every commit message before the command runs, and it
           counts.
      AFTER
    end

    def test_long_paragraph_stays_apart_from_its_neighbours
      assert_rewrapped <<~BEFORE, <<~AFTER
        Document hook policy

        Short paragraph.

        The guard checks every commit message before the command runs, and it counts:
        * characters
      BEFORE
        Document hook policy

        Short paragraph.

        The guard checks every commit message before the command runs, and it
        counts:
        * characters
      AFTER
    end

    def test_text_beside_a_long_bullet_stays_outside_it
      assert_rewrapped <<~BEFORE, <<~AFTER
        Document hook policy

        * The guard checks every commit message before the command runs, and it counts.
        Outside
      BEFORE
        Document hook policy

        * The guard checks every commit message before the command runs, and it
          counts.
        Outside
      AFTER
    end

    def test_long_indented_paragraph_keeps_its_indent
      assert_rewrapped "Document hook policy\n\n  #{"a" * 40} #{"b" * 40}\n",
                       "Document hook policy\n\n  #{"a" * 40}\n  #{"b" * 40}\n"
    end

    def test_paragraph_filling_seventy_two_characters_keeps_its_lines
      message = "Document hook policy\n\n#{"a" * 35} #{"b" * 36}\nc\nd\n"

      assert_rewrapped message, message
    end

    def test_line_of_seventy_three_characters_is_broken
      assert_rewrapped "Document hook policy\n\n#{"a" * 36} #{"b" * 36}\n",
                       "Document hook policy\n\n#{"a" * 36}\n#{"b" * 36}\n"
    end

    def test_well_formed_message_file_can_be_read_only
      with_commit_message("Document hook policy\n") do |path|
        File.chmod(0o444, path)

        assert_equal [0, ""], call("git commit -F #{path}", skills: true)
      end
    end

    def test_rewrapped_line_fills_seventy_two_characters
      assert_rewrapped "Document hook policy\n\n#{"a" * 35} #{"b" * 36} c",
                       "Document hook policy\n\n#{"a" * 35} #{"b" * 36}\nc"
    end

    def test_trailer_after_a_long_paragraph_stays_on_its_own_line
      assert_rewrapped <<~BEFORE, <<~AFTER
        Document hook policy

        The guard checks every commit message before the command runs, and it counts.
        Reviewed-by: Ada
      BEFORE
        Document hook policy

        The guard checks every commit message before the command runs, and it
        counts.
        Reviewed-by: Ada
      AFTER
    end

    {
      "code" => "    run #{"word " * 20}",
      "a table row" => "| #{"word " * 20}",
      "a quote" => "> #{"word " * 20}",
      "a trailer" => "Reviewed-by: #{"word " * 20}"
    }.each do |name, line|
      define_method(
        "test_long_line_of_#{name.tr(" ", "_")}_is_left_to_the_agent"
      ) do
        message = "Document hook policy\n\n#{line}\n"
        with_commit_message(message) do |path|
          assert_equal commit_format(
                         "line 3 has #{line.length} characters (at most 72)"
                       ),
                       call("git commit -F #{path}", skills: true)
          assert_equal message, File.read(path)
        end
      end
    end

    def test_message_with_a_fenced_block_is_left_to_the_agent
      message = "Document hook policy\n\n```\nrun #{"word " * 20}\n```\n"
      with_commit_message(message) do |path|
        assert_equal commit_format("line 4 has 104 characters (at most 72)"),
                     call("git commit -F #{path}", skills: true)
        assert_equal message, File.read(path)
      end
    end

    def test_every_broken_rule_is_named
      message = "fix the hook policy check for scripts and shell strings.\n"
      with_commit_message(message) do |path|
        assert_equal commit_format(
                       "the subject does not start with a capital letter",
                       "the subject has 56 characters (at most 50)",
                       "the subject ends with a period"
                     ),
                     call("git commit -F #{path}", skills: true)
      end
    end

    def test_inline_commit_message_inside_a_script_needs_a_file
      Dir.mktmpdir do |directory|
        File.write("#{directory}/commit.sh", "git commit -m 'fixed stuff.'\n")

        assert_equal [2, COMMIT_FILE_MESSAGE],
                     call("sh commit.sh", cwd: directory, skills: true)
      end
    end

    %w[-h --help].each do |option|
      define_method("test_reading_commit_help_with_#{option}_is_allowed") do
        assert_equal [0, ""], call("git commit #{option}")
      end
    end

    def test_fixup_commit_keeps_its_message
      assert_equal [0, ""], call("git commit --fixup HEAD")
    end

    def test_commit_that_opens_an_editor_needs_a_message_file
      assert_equal [2, COMMIT_FILE_MESSAGE], call("git commit", skills: true)
    end

    def test_no_edit_commit_keeps_its_message
      assert_equal [0, ""], call("git commit --no-edit")
    end

    [
      "-m ready",
      "-am ready",
      "-mready",
      "--message=ready",
      "--message ready"
    ].each do |message|
      define_method("test_no_edit_commit_given_#{message}_needs_a_file") do
        assert_equal [2, COMMIT_FILE_MESSAGE],
                     call("git commit --no-edit #{message}", skills: true)
      end
    end

    %w[-F --file=].each do |option|
      define_method("test_no_edit_commit_checks_the_file_given_by_#{option}") do
        with_commit_message("document hook policy\n") do |path|
          separator = option.end_with?("=") ? "" : " "

          assert_equal commit_format(
                         "the subject does not start with a capital letter"
                       ),
                       call(
                         "git commit --amend --no-edit #{option}#{separator}#{path}",
                         skills: true
                       )
        end
      end
    end

    def test_no_edit_commit_with_other_options_keeps_its_message
      assert_equal [0, ""], call("git commit --amend --no-edit -a -tmessage")
    end

    def test_fixup_commit_with_attached_target_keeps_its_message
      assert_equal [0, ""], call("git commit --fixup=HEAD")
    end

    def test_commit_reusing_a_message_keeps_it
      assert_equal [0, ""], call("git commit -q -C c4cff6e")
    end

    def test_commit_reusing_a_message_by_long_option_keeps_it
      assert_equal [0, ""], call("git commit --reuse-message c4cff6e")
    end

    def test_commit_reusing_an_attached_message_keeps_it
      assert_equal [0, ""], call("git commit --reuse-message=c4cff6e")
    end

    private

    def assert_rewrapped(before, after)
      with_commit_message(before) do |path|
        assert_equal [0, ""], call("git commit -F #{path}", skills: true)
        assert_equal after, File.read(path)
      end
    end

    def unchecked_message(path)
      "BLOCKED: agent-guard checks the commit message before the command runs, so #{path} must already exist at a literal path. Write the message file first, then run git commit -F with that literal path in a separate command.\n"
    end
  end
end
