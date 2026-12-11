require_relative "../support/guard_helpers"

module AgentHooks
  class CommitPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Commit*"
    cover "AgentHooks::Guard::Policies.written_commit?"

    def test_commit_message_comes_from_a_file
      assert_equal [2, COMMIT_FILE_MESSAGE],
                   call("git commit -m ready", change_writing: true)
    end

    def test_well_formed_commit_message_is_allowed
      with_commit_message(
        "Document hook policy\n\nExplain why it changes.\n"
      ) do |path|
        assert_equal [0, ""],
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_message_path_can_be_relative_to_the_working_directory
      Dir.mktmpdir do |directory|
        File.write("#{directory}/message", "Document hook policy\n")

        assert_equal [0, ""],
                     call(
                       "git commit -F message",
                       cwd: directory,
                       change_writing: true
                     )
      end
    end

    def test_commit_message_cannot_come_from_standard_input
      assert_equal [2, COMMIT_FILE_MESSAGE],
                   call("git commit -F -", change_writing: true)
    end

    def test_commit_message_file_named_by_a_variable_must_be_literal
      assert_equal [2, unchecked_message("$S/message")],
                   call(
                     "S=/tmp; git commit -F $S/message",
                     change_writing: true
                   )
    end

    def test_commit_message_file_written_in_the_same_command_comes_first
      assert_equal [2, unchecked_message("/missing/message")],
                   call(
                     "printf 'Ready\\n' > /missing/message && git commit -F /missing/message",
                     change_writing: true
                   )
    end

    def test_commit_message_flag_can_close_a_group_of_short_options
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call("git commit -qF #{path}", change_writing: true)
      end
    end

    def test_commit_message_file_can_use_the_long_option
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call("git commit --file #{path}", change_writing: true)
      end
    end

    def test_commit_message_file_can_join_the_long_option
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call("git commit --file=#{path}", change_writing: true)
      end
    end

    def test_commit_message_flag_requires_a_path
      assert_equal [2, COMMIT_FILE_MESSAGE],
                   call("git commit -F", change_writing: true)
    end

    def test_commit_message_flag_can_follow_other_options
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call(
                       "git commit --allow-empty -F #{path}",
                       change_writing: true
                     )
      end
    end

    def test_empty_commit_message_is_rejected
      with_commit_message("") do |path|
        assert_equal commit_format("the message is empty"),
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_message_accepts_length_boundaries
      with_commit_message("A#{"b" * 49}\n\n#{"c" * 72}\n") do |path|
        assert_equal [0, ""],
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_in_a_command_chain_uses_its_message_file
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""],
                     call(
                       "git status && git commit -F #{path}",
                       change_writing: true
                     )
      end
    end

    def test_commit_subject_starts_with_a_capital
      with_commit_message("document hook policy\n") do |path|
        assert_equal commit_format(
                       "the subject does not start with a capital letter"
                     ),
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_subject_has_at_most_fifty_characters
      with_commit_message("A" * 51) do |path|
        assert_equal commit_format(
                       "the subject has 51 characters (at most 50)"
                     ),
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_subject_has_no_trailing_period
      with_commit_message("Document hook policy.\n") do |path|
        assert_equal commit_format("the subject ends with a period"),
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_body_follows_a_blank_line
      with_commit_message(
        "Document hook policy\nExplain why it changes.\n"
      ) do |path|
        assert_equal commit_format("line 2 is not blank"),
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_commit_body_lines_have_at_most_seventy_two_characters
      with_commit_message("Document hook policy\n\n#{"A" * 73}\n") do |path|
        assert_equal commit_format("line 3 has 73 characters (at most 72)"),
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_every_commit_body_line_has_at_most_seventy_two_characters
      message = "Document hook policy\n\nShort line\n#{"A" * 73}\n"
      with_commit_message(message) do |path|
        assert_equal commit_format("line 4 has 73 characters (at most 72)"),
                     call("git commit -F #{path}", change_writing: true)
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
                     call("git commit -F #{path}", change_writing: true)
      end
    end

    def test_inline_commit_message_inside_a_script_needs_a_file
      Dir.mktmpdir do |directory|
        File.write("#{directory}/commit.sh", "git commit -m 'fixed stuff.'\n")

        assert_equal [2, COMMIT_FILE_MESSAGE],
                     call("sh commit.sh", cwd: directory, change_writing: true)
      end
    end

    def test_fixup_commit_keeps_its_message
      assert_equal [0, ""], call("git commit --fixup HEAD")
    end

    def test_no_edit_commit_keeps_its_message
      assert_equal [0, ""], call("git commit --no-edit")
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

    def unchecked_message(path)
      "BLOCKED: agent-guard checks the commit message before the command runs, so #{path} must already exist at a literal path. Write the message file first, then run git commit -F with that literal path in a separate command.\n"
    end
  end
end
