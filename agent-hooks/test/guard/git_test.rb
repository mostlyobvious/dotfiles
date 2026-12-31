require_relative "../support/guard_helpers"

module AgentHooks
  class GitPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Git.call"
    cover "AgentHooks::Guard::Policies::Git.description_decision"
    cover "AgentHooks::Guard::Policies::Git.commit_decision"
    cover "AgentHooks::Guard::Policies.blocked"

    def test_unrelated_git_command_is_allowed
      assert_equal [0, ""], call("git -C ~/Code/backend/backend status --short")
    end

    def test_inline_merge_request_description_is_blocked
      command = "glab mr update 42 --description=ready"
      reason =
        "passes an MR description inline. Use mr-describe <iid> <file> to update one, or --description-file <file> in the required creation script."

      assert_equal policy_blocked(command, reason), call(command)
    end

    def test_short_inline_merge_request_description_is_blocked
      command = "glab mr create -d ready"
      reason =
        "passes an MR description inline. Use mr-describe <iid> <file> to update one, or --description-file <file> in the required creation script."

      assert_equal policy_blocked(command, reason), call(command)
    end

    def test_creating_script_uses_description_file_instead_of_substitution
      Dir.mktmpdir do |directory|
        File.write(
          "#{directory}/publish.sh",
          "glab mr create --squash-before-merge=false --description \"$(cat mr-description.md)\"\n"
        )
        command = "./publish.sh"
        reason =
          "passes an MR description inline. Use mr-describe <iid> <file> to update one, or --description-file <file> in the required creation script."

        assert_equal policy_blocked(command, reason),
                     call(command, cwd: directory, skills: true)
      end
    end

    def test_separate_inline_merge_request_description_is_blocked
      command = "glab mr update 42 --description ready"
      reason =
        "passes an MR description inline. Use mr-describe <iid> <file> to update one, or --description-file <file> in the required creation script."

      assert_equal policy_blocked(command, reason), call(command)
    end

    def test_issue_description_is_not_treated_as_an_mr_description
      assert_equal [0, ""], call("glab issue update 42 --description ready")
    end

    def test_merge_request_view_is_not_treated_as_an_update
      assert_equal [0, ""], call("glab mr view 42 --description")
    end

    {
      "the long option" => "git commit --no-verify -F /tmp/message",
      "the short option" => "git commit -n -F /tmp/message",
      "combined short options" => "git commit -anF /tmp/message"
    }.each do |form, command|
      define_method("test_commit_cannot_skip_hooks_with_#{form}") do
        reason =
          "skips commit hooks with --no-verify. Fix what the hooks report, then commit again."

        assert_equal policy_blocked(command, reason), call(command)
      end
    end

    def test_an_attached_option_value_with_an_n_does_not_skip_hooks
      assert_equal [0, ""], call("git commit --no-edit -uno")
    end

    def test_noncommit_no_verify_option_is_allowed
      assert_equal [0, ""], call("git fetch --no-verify")
    end

    def test_description_file_is_not_an_inline_description
      with_session do |home, session|
        change_writing(home, session)
        merge_request(home, session)

        prompt(home, session, "go")
        assert_equal [0, ""],
                     call(
                       "glab mr update 42 --description-file /tmp/description",
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_commit_without_no_verify_is_allowed
      with_session do |home, session|
        change_writing(home, session)
        with_commit_message("Document hook policy\n\nExplain why.\n") do |path|
          assert_equal [0, ""],
                       call(
                         "git commit -F #{path}",
                         home: home,
                         session_id: session
                       )
        end
      end
    end
  end
end
