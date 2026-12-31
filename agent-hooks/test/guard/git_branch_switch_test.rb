require_relative "../support/guard_helpers"

module AgentHooks
  class GitBranchSwitchPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Git.call"
    cover "AgentHooks::Guard::Policies::Git.branch_switch_decision"
    cover "AgentHooks::Guard::Policies::Git.linked_worktree?"
    cover "AgentHooks::Guard::Policies.worktree_switch_reason"
    cover "AgentHooks::Guard::GitRepository.current"

    def test_switching_branches_inside_a_linked_worktree_is_blocked
      with_backend_worktree do |feature, home|
        command = "git switch -q --detach origin/other"
        reason =
          "uses git switch or checkout inside a linked worktree. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"<worktree name>\"} for another branch, or use git restore for files."

        assert_equal policy_blocked(command, reason),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_checking_out_a_branch_inside_a_linked_worktree_is_blocked
      with_backend_worktree do |feature, home|
        command = "git checkout other"
        reason =
          "uses git switch or checkout inside a linked worktree. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"<worktree name>\"} for another branch, or use git restore for files."

        assert_equal policy_blocked(command, reason),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_codex_switch_names_the_managed_worktree_command
      with_backend_worktree do |feature, home|
        command = "git switch other"
        reason =
          "uses git switch or checkout inside a linked worktree. Use agent-worktree create <name> for another branch or git restore for files."
        assert_equal policy_blocked(command, reason),
                     call(command, cwd: feature, home: home, host: "codex")
      end
    end

    def test_pi_branch_switch_names_its_available_tool
      with_backend_worktree do |feature, home|
        command = "git switch other"
        reason =
          "uses git switch or checkout inside a linked worktree. Use enter_worktree for another branch or git restore for files."

        assert_equal policy_blocked(command, reason),
                     call(command, cwd: feature, home: home, host: "pi")
      end
    end

    def test_other_git_commands_inside_a_linked_worktree_are_allowed
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call("git status --short", cwd: feature, home: home)
      end
    end

    def test_pi_switches_a_main_checkout_from_a_linked_worktree
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call(
                       "git -C ~/Code/backend switch other",
                       cwd: feature,
                       home: home,
                       host: "pi"
                     )
      end
    end

    def test_restoring_files_from_a_commit_inside_a_linked_worktree_is_allowed
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call(
                       "git checkout b225f7f -- Gemfile Gemfile.lock",
                       cwd: feature,
                       home: home
                     )
      end
    end

    def test_taking_one_side_of_a_conflict_inside_a_linked_worktree_is_allowed
      with_backend_worktree do |feature, home|
        %w[--ours --theirs].each do |side|
          assert_equal [0, ""],
                       call(
                         "git checkout #{side} Gemfile.lock",
                         cwd: feature,
                         home: home
                       )
        end
      end
    end

    def test_switching_another_linked_worktree_is_blocked
      with_two_backend_worktrees do |feature, _other, home|
        command = "git -C ~/Code/worktrees/backend/other switch feature"

        assert_branch_switch_blocked(command, cwd: feature, home: home)
      end
    end

    def test_home_variable_resolves_the_branch_switch_target
      with_two_backend_worktrees do |feature, _other, home|
        command = "git -C $HOME/Code/worktrees/backend/other switch feature"

        assert_branch_switch_blocked(command, cwd: feature, home: home)
      end
    end

    def test_relative_path_resolves_the_branch_switch_target
      with_two_backend_worktrees do |feature, _other, home|
        command = "git -C ../other switch feature"

        assert_branch_switch_blocked(command, cwd: feature, home: home)
      end
    end

    def test_switching_branches_inside_a_main_checkout_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""], call("git switch other", cwd: backend, home: home)
      end
    end

    def test_switching_branches_outside_a_repository_is_allowed
      Dir.mktmpdir do |directory|
        assert_equal [0, ""], call("git switch other", cwd: directory)
      end
    end

    def test_checking_out_a_branch_inside_a_main_checkout_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call("git checkout other", cwd: backend, home: home)
      end
    end

    private

    def with_two_backend_worktrees
      with_backend_worktree do |feature, home|
        other = "#{home}/Code/worktrees/backend/other"
        git(
          "-C",
          "#{home}/Code/backend",
          "worktree",
          "add",
          "--quiet",
          "-b",
          "other",
          other
        )
        yield feature, other, home
      end
    end

    def assert_branch_switch_blocked(command, cwd:, home:)
      reason =
        "uses git switch or checkout inside a linked worktree. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"<worktree name>\"} for another branch, or use git restore for files."
      assert_equal policy_blocked(command, reason),
                   call(command, cwd: cwd, home: home)
    end
  end
end
