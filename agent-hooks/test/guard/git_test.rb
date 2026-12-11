require_relative "../support/guard_helpers"

module AgentHooks
  class GitPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Git.call"
    cover "AgentHooks::Guard::Policies::Git.worktree_decision"
    cover "AgentHooks::Guard::Policies::Git.description_decision"
    cover "AgentHooks::Guard::Policies::Git.commit_decision"
    cover "AgentHooks::Guard::Policies.blocked"

    def test_unrelated_git_command_is_allowed
      assert_equal [0, ""], call("git -C ~/Code/backend/backend status --short")
    end

    def test_dotfiles_worktree_from_main_checkout_is_blocked
      command = "git worktree add ../feature"
      reason =
        "adds a worktree to dotfiles. Edit dotfiles in its main checkout instead."

      assert_equal policy_blocked(command, reason),
                   call(command, cwd: "/Users/agent/Code/dotfiles")
    end

    def test_dotfiles_worktree_named_in_command_is_blocked
      command =
        "git -C ~/Code/backend/backend worktree add ~/Code/dotfiles/feature"
      reason =
        "adds a worktree to dotfiles. Edit dotfiles in its main checkout instead."

      assert_equal policy_blocked(command, reason), call(command)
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
                     call(command, cwd: directory, change_writing: true)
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

    def test_commit_cannot_skip_hooks
      command = "git commit --no-verify -F /tmp/message"
      reason =
        "skips commit hooks with --no-verify. Fix what the hooks report, then commit again."

      assert_equal policy_blocked(command, reason), call(command)
    end

    def test_noncommit_no_verify_option_is_allowed
      assert_equal [0, ""], call("git fetch --no-verify")
    end

    def test_dotfiles_cwd_does_not_block_unrelated_command
      assert_equal [0, ""],
                   call("git status", cwd: "/Users/agent/Code/dotfiles")
    end

    def test_dotfiles_cwd_allows_worktree_listing
      assert_equal [0, ""],
                   call("git worktree list", cwd: "/Users/agent/Code/dotfiles")
    end

    def test_dotfiles_cwd_allows_other_add_subcommands
      assert_equal [0, ""],
                   call("git branch add", cwd: "/Users/agent/Code/dotfiles")
    end

    def test_dotfiles_worktree_under_worktrees_directory_is_blocked
      command = "git worktree add ~/worktrees/dotfiles/feature"
      reason =
        "adds a worktree to dotfiles. Edit dotfiles in its main checkout instead."

      assert_equal policy_blocked(command, reason), call(command)
    end

    def test_dotfiles_worktree_from_subdirectory_is_blocked
      command = "git worktree add ../feature"
      reason =
        "adds a worktree to dotfiles. Edit dotfiles in its main checkout instead."

      assert_equal policy_blocked(command, reason),
                   call(command, cwd: "/Users/agent/Code/dotfiles/modules")
    end

    def test_worktree_outside_dotfiles_is_left_to_the_worktree_policy
      assert_equal blocked, call("git worktree add ../feature")
    end

    def test_other_repository_worktree_from_dotfiles_is_left_to_the_worktree_policy
      command =
        "git -C ~/Code/backend/backend worktree add ~/Code/worktrees/backend/feature"

      assert_equal blocked, call(command, cwd: "/Users/agent/Code/dotfiles")
    end

    def test_dotfiles_worktree_named_by_git_directory_is_blocked
      command = "git -C ../dotfiles worktree add ../feature"
      reason =
        "adds a worktree to dotfiles. Edit dotfiles in its main checkout instead."

      assert_equal policy_blocked(command, reason),
                   call(command, cwd: "/Users/agent/Code/backend")
    end

    def test_description_file_is_not_an_inline_description
      with_session do |home, session|
        change_writing(home, session)
        merge_request(home, session)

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
