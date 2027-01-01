require_relative "../support/guard_helpers"

module AgentHooks
  class GitApprovalPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard.run"
    cover "AgentHooks::Guard::Policies::Git.call"
    cover "AgentHooks::Guard::Policies::Git.push_decision"
    cover "AgentHooks::Guard::Policies::Git.discard_decision"
    cover "AgentHooks::Guard::Policies::Git.forced?"
    cover "AgentHooks::Guard::Policies.require_go"
    cover "AgentHooks::Guard::Policies.approval_decision"
    cover "AgentHooks::Guard::GitRepository.tracked_changes?"
    cover "AgentHooks::Guard::Facts.approve"
    cover "AgentHooks::Guard::Facts.covers?"
    cover "AgentHooks::Guard::Facts.prompt"
    cover "AgentHooks::Guard::Facts.spend"

    def test_push_to_main_after_go_is_allowed
      with_session do |home, session|
        command = "git push origin main"
        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)

        prompt(home, session, "go")

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_restore_all_after_go_is_allowed
      with_changed_file do |backend, home|
        session = "session"
        call("git restore .", cwd: backend, home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git restore .",
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_clean_worktree_allows_a_hard_reset
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call("git reset --hard HEAD", cwd: backend, home: home)
      end
    end

    def test_untracked_file_allows_a_hard_reset
      with_repositories do |backend, home|
        File.write("#{backend}/notes.txt", "draft\n")

        assert_equal [0, ""],
                     call("git reset --hard HEAD", cwd: backend, home: home)
      end
    end

    def test_clean_worktree_allows_restoring_everything_from_a_ref
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "git restore --source=backup --staged --worktree -- .",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_clean_worktree_allows_checking_out_everything
      with_repositories do |backend, home|
        assert_equal [0, ""], call("git checkout .", cwd: backend, home: home)
      end
    end

    def test_tracked_change_requires_go_to_restore_everything
      with_changed_file do |backend, home|
        command = "git restore --source=backup --staged --worktree -- ."

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git restore \\.'."
                     ),
                     call(command, cwd: backend, home: home)
      end
    end

    def test_tracked_change_requires_go_to_check_out_everything
      with_changed_file do |backend, home|
        command = "git checkout ."

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git checkout \\.'."
                     ),
                     call(command, cwd: backend, home: home)
      end
    end

    {
      "git restore ./" => "git restore \\.",
      "git restore :/" => "git restore \\.",
      "git checkout ./" => "git checkout \\.",
      "git checkout HEAD -- :/" => "git checkout \\.",
      "git checkout -f" => "git checkout -f",
      "git checkout --force main" => "git checkout -f",
      "git switch -f main" => "git switch -f",
      "git switch --discard-changes main" => "git switch -f"
    }.each do |command, pattern|
      define_method("test_tracked_change_requires_go_for_#{command}") do
        with_changed_file do |backend, home|
          assert_equal needs_go(
                         command,
                         "matches dangerous pattern '#{pattern}'."
                       ),
                       call(command, cwd: backend, home: home)
        end
      end
    end

    ["git checkout -f", "git switch -f main"].each do |command|
      define_method("test_clean_worktree_allows_#{command}") do
        with_repositories do |backend, home|
          assert_equal [0, ""], call(command, cwd: backend, home: home)
        end
      end
    end

    def test_a_branch_switch_that_keeps_changes_needs_no_go
      with_changed_file do |backend, home|
        assert_equal [0, ""], call("git switch main", cwd: backend, home: home)
      end
    end

    {
      "long" => "git restore --staged .",
      "short" => "git restore -S ."
    }.each do |name, command|
      define_method(
        :"test_unstaging_everything_keeps_changes_without_go_#{name}"
      ) do
        with_changed_file(staged: true) do |backend, home|
          assert_equal [0, ""], call(command, cwd: backend, home: home)
        end
      end
    end

    def test_unstaging_and_restoring_the_worktree_requires_go
      with_changed_file(staged: true) do |backend, home|
        command = "git restore --staged -W ."

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git restore \\.'."
                     ),
                     call(command, cwd: backend, home: home)
      end
    end

    def test_tracked_worktree_change_requires_go_for_a_hard_reset
      with_changed_file do |backend, home|
        command = "git reset --hard HEAD"

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git reset --hard'."
                     ),
                     call(command, cwd: backend, home: home)
      end
    end

    def test_tracked_change_requires_go_for_an_alias_of_a_hard_reset
      with_changed_file do |backend, home|
        git("-C", backend, "config", "alias.rh", "reset --hard")

        assert_equal needs_go(
                       "git rh",
                       "matches dangerous pattern 'git reset --hard'."
                     ),
                     call("git rh", cwd: backend, home: home)
      end
    end

    def test_staged_change_requires_go_for_a_hard_reset
      with_changed_file(staged: true) do |backend, home|
        command = "git reset --hard HEAD"

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git reset --hard'."
                     ),
                     call(command, cwd: backend, home: home)
      end
    end

    def test_hard_reset_checks_the_repository_named_with_git_c
      with_changed_file do |backend, home|
        command = "git -C #{backend} reset --hard HEAD"

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git reset --hard'."
                     ),
                     call(command, cwd: home, home: home)
      end
    end

    def test_hard_reset_after_go_is_allowed
      with_changed_file do |backend, home|
        session = "session"
        command = "git reset --hard origin/main"
        call(command, cwd: backend, home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_typed_before_a_dirty_hard_reset_allows_one_reset
      with_changed_file do |backend, home|
        session = "session"
        command = "git reset --hard HEAD"
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
        observe(home, session, "Bash", command: command)
        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git reset --hard'."
                     ),
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_completed_approval_does_not_block_a_later_proactive_reset
      with_changed_file do |backend, home|
        session = "session"
        first = "git reset --hard HEAD"
        call(first, cwd: backend, home: home, session_id: session)
        prompt(home, session, "go")
        call(first, cwd: backend, home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git reset --hard HEAD~1",
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_typed_before_a_push_to_main_allows_one_push
      with_session do |home, session|
        command = "git push origin main"
        prompt(home, session, "go")

        assert_equal [0, ""], call(command, home: home, session_id: session)
        observe(home, session, "Bash", command: command)
        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_typed_before_the_block_does_not_allow_a_branch_deletion
      with_session do |home, session|
        command = "git push origin :feature"
        prompt(home, session, "go")

        assert_equal needs_go(command, "deletes remote branches."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_allows_only_the_blocked_command
      with_changed_file do |backend, home|
        session = "session"
        call(
          "git push origin main",
          cwd: backend,
          home: home,
          session_id: session
        )
        prompt(home, session, "go")
        command = "git reset --hard HEAD~1"
        expected =
          "BLOCKED: '#{command}' matches dangerous pattern 'git reset --hard'. Ask the user for exact 'go', then retry.\n"

        assert_equal [2, expected],
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_allows_a_reworded_retry_of_the_blocked_push
      with_session do |home, session|
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git push origin main 2>&1 | tail -1",
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_allows_a_push_after_an_abandoned_push_block
      with_session do |home, session|
        call("git push origin master", home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git push origin main",
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_for_a_push_does_not_carry_over_to_a_blocked_reset
      with_changed_file do |backend, home|
        session = "session"
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "go")
        command = "git reset --hard HEAD~1"
        call(command, cwd: backend, home: home, session_id: session)

        assert_equal needs_go(
                       command,
                       "matches dangerous pattern 'git reset --hard'."
                     ),
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_approved_push_leaves_a_later_early_go_for_a_reset
      with_changed_file do |backend, home|
        session = "session"
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "go")
        call("git push origin main", home: home, session_id: session)
        observe(home, session, "Bash", command: "git push origin main")
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git reset --hard HEAD~1",
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_approved_push_may_be_repeated_until_it_runs
      with_approved_push do |home, session, command|
        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_go_is_spent_when_the_push_runs
      with_approved_push do |home, session, command|
        observe(home, session, "Bash", command: command)

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_is_spent_when_the_push_fails
      with_approved_push do |home, session, command|
        assert_equal [0, "", nil],
                     observe_failure(home, session, "Bash", command: command)

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_a_failed_edit_leaves_the_approved_push_unspent
      with_approved_push do |home, session, command|
        observe_failure(home, session, "Edit", file_path: "/tmp/notes.txt")

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_another_command_leaves_the_approved_push_unspent
      with_approved_push do |home, session, command|
        observe(home, session, "Bash", command: "git status")
        observe_failure(home, session, "Bash", command: "git fetch origin")

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_a_second_go_renews_an_approved_deletion_that_never_ran
      with_session do |home, session|
        command = "git push origin --delete feature"
        2.times do
          call(command, home: home, session_id: session)
          prompt(home, session, "go")
        end

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_a_renewed_go_for_a_deletion_does_not_allow_a_forced_clean
      with_session do |home, session|
        2.times do
          call(
            "git push origin --delete feature",
            home: home,
            session_id: session
          )
          prompt(home, session, "go")
        end

        assert_equal needs_go(
                       "git clean -f",
                       "matches dangerous pattern 'git clean -f'."
                     ),
                     call("git clean -f", home: home, session_id: session)
      end
    end

    def test_another_message_withdraws_an_approved_push
      with_approved_push do |home, session, command|
        prompt(home, session, "wait")

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    {
      "task notification" => "<task-notification>\n<task-id>b7</task-id>",
      "agent message" => "<agent-message from=\"b7\">\nDone"
    }.each do |name, text|
      define_method("test_#{name.tr(" ", "_")}_keeps_an_approved_push") do
        with_approved_push do |home, session, command|
          assert_equal [0, "", nil], prompt(home, session, text)

          assert_equal [0, ""], call(command, home: home, session_id: session)
        end
      end
    end

    def test_approval_covers_only_the_approved_wording
      with_approved_push do |home, session, _|
        command = "git push backup main"

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_script_that_gained_a_branch_deletion_needs_another_go
      with_session do |home, session|
        script = "#{home}/release.sh"
        File.write(script, "git push origin main\n")
        command = "bash #{script}"
        prompt(home, session, "go")
        assert_equal [0, ""], call(command, home: home, session_id: session)

        File.write(
          script,
          "git push origin main\ngit push origin --delete old\n"
        )

        assert_equal needs_go(
                       command,
                       "pushes a protected branch and deletes remote branches."
                     ),
                     call(command, home: home, session_id: session)
      end
    end

    def test_other_prompt_does_not_allow_a_hard_reset
      with_changed_file do |backend, home|
        session = "session"
        command = "git reset --hard origin/main"
        call(command, cwd: backend, home: home, session_id: session)
        prompt(home, session, "go ahead")
        expected =
          "BLOCKED: '#{command}' matches dangerous pattern 'git reset --hard'. Ask the user for exact 'go', then retry.\n"

        assert_equal [2, expected],
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_after_a_refusal_does_not_allow_the_refused_deletion
      with_session do |home, session|
        command = "git push origin --delete feature"
        call(command, home: home, session_id: session)
        prompt(home, session, "no, keep it")
        prompt(home, session, "go")

        assert_equal needs_go(command, "deletes remote branches."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_refused_push_leaves_a_later_early_go_for_a_reset
      with_changed_file do |backend, home|
        session = "session"
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "never mind")
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git reset --hard HEAD~1",
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_without_a_session_is_not_remembered
      Dir.mktmpdir do |home|
        command = "git push origin main"
        call(command, home: home)
        prompt(home, nil, "go")

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home)
      end
    end

    def test_one_go_allows_a_push_to_main_and_a_branch_deletion
      with_session do |home, session|
        command = "git push origin main && git push origin --delete feature"
        assert_equal needs_go(
                       command,
                       "pushes a protected branch and deletes remote branches."
                     ),
                     call(command, home: home, session_id: session)

        prompt(home, session, "go")

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_one_go_allows_two_pushes_in_one_command
      with_session do |home, session|
        command = "git push origin main && git push backup main"
        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)

        prompt(home, session, "go")

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_go_for_two_approvals_allows_one_of_them_alone
      with_session do |home, session|
        call(
          "git push origin main && git push origin --delete feature",
          home: home,
          session_id: session
        )
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git push origin --delete feature",
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_for_two_pushes_allows_one_of_them_alone
      with_session do |home, session|
        call(
          "git push origin main && git push backup main",
          home: home,
          session_id: session
        )
        prompt(home, session, "go")

        assert_equal [0, ""],
                     call(
                       "git push backup main",
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_for_a_push_does_not_cover_an_added_branch_deletion
      with_session do |home, session|
        command = "git push origin main && git push origin --delete feature"
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal needs_go(
                       command,
                       "pushes a protected branch and deletes remote branches."
                     ),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_for_one_push_does_not_allow_two
      with_session do |home, session|
        command = "git push origin main && git push backup main"
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_typed_before_two_pushes_allows_neither
      with_session do |home, session|
        command = "git push origin main && git push backup main"
        prompt(home, session, "go")

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_survives_a_block_by_another_rule
      with_session do |home, session|
        call("git push origin main", home: home, session_id: session)
        prompt(home, session, "go")
        call("git push origin main > push.log", home: home, session_id: session)

        assert_equal [0, ""],
                     call(
                       "git push origin main",
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_still_guards_a_force_push_after_a_discard
      with_changed_file do |backend, home|
        session = "session"
        command = "git restore . && git push --force origin feature"
        call(command, cwd: backend, home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal policy_blocked(command, FORCE_PUSH_REASON),
                     call(
                       command,
                       cwd: backend,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_go_does_not_allow_a_force_push
      with_session do |home, session|
        command = "git push --force origin feature"
        prompt(home, session, "go")

        assert_equal policy_blocked(command, FORCE_PUSH_REASON),
                     call(command, home: home, session_id: session)
      end
    end

    def test_go_still_guards_later_commands_in_a_chain
      with_session do |home, session|
        command = "git push origin main && git push --force origin feature"
        call(command, home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal policy_blocked(command, FORCE_PUSH_REASON),
                     call(command, home: home, session_id: session)
      end
    end

    def test_soft_reset_is_allowed
      assert_equal [0, ""], call("git reset --soft HEAD")
    end

    def test_clean_without_force_is_allowed
      assert_equal [0, ""], call("git clean -d")
    end

    def test_checkout_of_one_file_is_allowed
      assert_equal [0, ""], call("git checkout file.rb")
    end

    def test_restore_of_one_file_is_allowed
      assert_equal [0, ""], call("git restore file.rb")
    end

    def test_unrelated_reset_subcommand_is_allowed
      assert_equal [0, ""], call("tool reset --soft")
    end

    def test_unrelated_hard_option_is_allowed
      assert_equal [0, ""], call("tool hard --hard")
    end

    def test_nested_reset_in_another_git_subcommand_is_blocked
      command = "git config reset --hard"

      assert_equal needs_go(
                     command,
                     "matches dangerous pattern 'reset --hard'."
                   ),
                   call(command)
    end

    def test_clean_with_other_arguments_is_blocked
      command = "git clean -fd ignored"
      expected =
        "BLOCKED: '#{command}' matches dangerous pattern 'git clean -fd'. Ask the user for exact 'go', then retry.\n"

      assert_equal [2, expected], call(command)
    end

    {
      "hard reset" => ["git reset --hard HEAD~1", "git reset --hard"],
      "clean directories" => ["git clean -fd", "git clean -fd"],
      "clean files" => ["git clean -f", "git clean -f"],
      "clean by the long option" => ["git clean --force -d", "git clean -f"],
      "checkout all" => ["git checkout .", "git checkout \\."],
      "restore all" => ["git restore .", "git restore \\."],
      "nested reset" => ["tool reset --hard", "reset --hard"]
    }.each do |name, (command, pattern)|
      define_method("test_#{name.tr(" ", "_")}_is_blocked") do
        expected =
          "BLOCKED: '#{command}' matches dangerous pattern '#{pattern}'. Ask the user for exact 'go', then retry.\n"

        with_changed_file do |backend, home|
          assert_equal [2, expected], call(command, cwd: backend, home: home)
        end
      end
    end

    private

    def with_approved_push
      with_session do |home, session|
        command = "git push origin main"
        call(command, home: home, session_id: session)
        prompt(home, session, "go")
        call(command, home: home, session_id: session)
        yield home, session, command
      end
    end

    def with_changed_file(staged: false)
      with_repositories do |backend, home|
        path = "#{backend}/tracked"
        File.write(path, "changed\n")
        git("-C", backend, "add", "tracked") if staged
        yield backend, home
      end
    end
  end
end
