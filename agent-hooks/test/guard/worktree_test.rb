require_relative "../support/guard_helpers"

module AgentHooks
  class WorktreePolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Worktree*"
    cover "AgentHooks::Guard::Policies::Worktree.call"
    cover "AgentHooks::Guard.run"
    cover "AgentHooks::Guard::Policies.worktree_creation_message"
    cover "AgentHooks::Guard::Policies.worktree_entry_message"

    def test_direct_worktree_creation_is_blocked
      assert_equal blocked, call("git worktree add ../feature")
    end

    def test_pi_worktree_creation_names_its_available_tool
      command = "git worktree add ../feature"
      message =
        "BLOCKED: use the enter_worktree tool instead of git worktree add so the session moves to the worktree. For another repository's worktree, run git -C <repository> worktree add ~/Code/worktrees/<repository name>/<name>.\n"

      assert_equal [2, message], call(command, host: "pi")
    end

    def test_codex_uses_the_working_directory_instead_of_cd
      with_repositories do |backend, home|
        status, message =
          call(
            "cd ~/Code/worktrees/backend/feature && git status",
            cwd: backend,
            home: home,
            host: "codex"
          )
        assert_equal 2, status
        assert_includes message,
                        "set the working directory to #{home}/Code/worktrees/backend/feature"
      end
    end

    def test_explicit_repository_worktree_creation_is_blocked
      assert_equal blocked,
                   call("git -C ~/Code/backend/backend worktree add ../feature")
    end

    def test_worktree_creation_after_another_command_is_blocked
      assert_equal blocked, call("printf ready && git worktree add ../feature")
    end

    def test_codex_merges_from_the_main_checkout
      with_backend_worktree do |_feature, home|
        assert_equal [0, ""],
                     call(
                       "git merge --ff-only feature",
                       cwd: "#{home}/Code/backend",
                       home: home,
                       host: "codex"
                     )
      end
    end

    def test_a_service_owner_keeps_the_worktree_until_cleanup
      with_backend_worktree do |feature, home|
        hold_services(home, feature)
        %w[claude pi codex].each do |host|
          [feature, "feature"].each do |target|
            status, message =
              call(
                "git worktree remove --force #{target}",
                cwd: "#{home}/Code/backend",
                home: home,
                host: host
              )
            assert_equal 2, status
            assert_includes message,
                            "would remove #{feature} before service cleanup"
          end
        end
        hold_services(home)
        assert_equal [0, ""],
                     call(
                       "git worktree remove #{feature}",
                       home: home,
                       host: "codex"
                     )
      end
    end

    {
      "by_a_relative_path_after_another_command" =>
        "git status && git worktree remove ../worktrees/backend/feature",
      "by_a_home_path_after_a_help_request" =>
        "git worktree remove -h; git worktree remove ~/Code/worktrees/backend/feature",
      "by_name_before_an_option" => "git worktree remove feature --force"
    }.each do |form, command|
      define_method("test_removal_#{form}_finds_the_lease") do
        with_backend_worktree do |feature, home|
          hold_services(home, feature)

          status, message =
            call(command, cwd: "#{home}/Code/backend", home: home)

          assert_equal 2, status
          assert_includes message, "would remove #{feature}"
        end
      end
    end

    def test_removal_ignores_leases_for_another_name_or_repository
      with_backend_worktree do |_feature, home|
        hold_services(
          home,
          "#{home}/Code/worktrees/backend/other",
          "#{home}/Code/worktrees/renovate/feature"
        )
        assert_equal [0, ""],
                     call(
                       "git worktree remove feature",
                       cwd: "#{home}/Code/backend",
                       home: home
                     )
      end
    end

    {
      "locking_the_worktree" => "git worktree lock feature",
      "removing_a_remote_with_its_name" => "git remote remove feature"
    }.each do |action, command|
      define_method("test_a_lease_allows_#{action}") do
        with_backend_worktree do |feature, home|
          hold_services(home, feature)

          assert_equal [0, ""],
                       call(command, cwd: "#{home}/Code/backend", home: home)
        end
      end
    end

    def test_removal_finds_leases_in_the_configured_state_directory
      with_backend_worktree do |feature, home|
        ENV["XDG_STATE_HOME"] = "#{home}/custom-state"
        hold_services(home, feature, state: ENV.fetch("XDG_STATE_HOME"))

        status, message =
          call(
            "git worktree remove #{feature}",
            cwd: "#{home}/Code/backend",
            home: home
          )
        assert_equal 2, status
        assert_includes message, "would remove #{feature}"
      end
    ensure
      ENV.delete("XDG_STATE_HOME")
    end

    def test_worktree_list_is_allowed
      assert_equal [0, ""], call("git worktree list")
    end

    def test_other_command_with_add_argument_is_allowed
      assert_equal [0, ""], call("git branch add")
    end

    def test_other_repository_worktree_creation_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "git -C ~/Code/renovate worktree add -b job ~/Code/worktrees/renovate/job origin/main",
                       cwd: backend,
                       home: home
                     )
        assert_equal [0, ""],
                     call(
                       "git -C $HOME/Code/renovate worktree add $HOME/Code/worktrees/renovate/job",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_relative_worktree_paths_follow_the_named_repository
      with_repositories do |backend, home|
        app = "#{backend}/app"
        FileUtils.mkdir_p(app)

        assert_equal [0, ""],
                     call(
                       "git -C ../../renovate worktree add ../worktrees/renovate/job",
                       cwd: app,
                       home: home
                     )
      end
    end

    def test_other_repository_worktree_created_after_cd_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "cd ~/Code/renovate && git worktree add ~/Code/worktrees/renovate/job",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_other_repository_worktree_outside_its_worktree_directory_is_blocked
      with_repositories do |backend, home|
        assert_equal blocked,
                     call(
                       "git -C ~/Code/renovate worktree add ~/Code/worktrees/backend/job",
                       cwd: backend,
                       home: home
                     )
        assert_equal blocked,
                     call(
                       "git -C ~/Code/renovate worktree add ~/Code/worktrees/renovate/job/app",
                       cwd: backend,
                       home: home
                     )
        assert_equal blocked,
                     call(
                       "git -C ~/Code/renovate worktree add ~/Code/worktrees/renovate/",
                       cwd: backend,
                       home: home
                     )
        assert_equal blocked,
                     call(
                       "git -C ~/Code/renovate worktree add /tmp/Code/worktrees/renovate/job",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_session_repository_worktree_creation_is_blocked
      with_repositories do |backend, home|
        assert_equal blocked,
                     call(
                       "git -C ~/Code/backend worktree add ~/Code/worktrees/backend/job",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_worktree_creation_for_a_missing_repository_is_blocked
      with_repositories do |backend, home|
        assert_equal blocked,
                     call(
                       "git -C ~/Code/missing worktree add ~/Code/worktrees/missing/job",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_entering_a_missing_worktree_asks_the_host_to_create_it_by_name
      with_repositories do |backend, home|
        message =
          "BLOCKED: this session runs in #{backend}. Call EnterWorktree with {\"name\":\"feature\"} to create or reuse the worktree; if it reports \"Already in a worktree session\", call ExitWorktree with {\"action\":\"keep\"} first. Then rerun the command without cd.\n"

        assert_equal [2, message],
                     call(
                       "cd ~/Code/worktrees/backend/feature && bundle exec rake",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_pi_worktree_entry_names_its_available_tool
      with_repositories do |backend, home|
        message =
          "BLOCKED: this session runs in #{backend}. Use the enter_worktree tool with name feature to create or reuse the worktree, then rerun the command without cd.\n"

        assert_equal [2, message],
                     call(
                       "cd ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home,
                       host: "pi"
                     )
      end
    end

    def test_entering_an_existing_worktree_reuses_it_by_name
      with_repositories do |backend, home|
        FileUtils.mkdir_p("#{home}/Code/worktrees/backend/feature")
        message =
          "BLOCKED: this session runs in #{backend}. Call EnterWorktree with {\"name\":\"feature\"} to create or reuse the worktree; if it reports \"Already in a worktree session\", call ExitWorktree with {\"action\":\"keep\"} first. Then rerun the command without cd.\n"

        assert_equal [2, message],
                     call(
                       "cd ~/Code/worktrees/backend/feature && bundle exec rake",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_entering_another_repository_worktree_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "cd ~/Code/worktrees/renovate/job && bundle exec rake",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_entering_a_worktree_outside_a_repository_is_allowed
      assert_equal [0, ""], call("cd ~/Code/worktrees/backend/feature")
    end

    def test_entering_a_worktree_later_in_a_command_chain_is_blocked
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "printf ready && cd ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_a_script_that_enters_a_worktree_leaves_the_session_in_place
      with_repositories do |backend, home|
        File.write(
          "#{backend}/build.sh",
          "cd ~/Code/worktrees/backend/feature && make\n"
        )

        assert_equal [0, ""], call("sh build.sh", cwd: backend, home: home)
      end
    end

    def test_current_worktree_does_not_hide_a_later_worktree_transition
      with_backend_worktree do |feature, home|
        assert_equal create_worktree(feature, "other"),
                     call(
                       "cd ~/Code/worktrees/backend/feature && cd ~/Code/worktrees/backend/other",
                       cwd: feature,
                       home: home
                     )
      end
    end

    def test_entering_the_current_worktree_is_allowed
      with_backend_worktree do |feature, home|
        app = "#{feature}/app"
        FileUtils.mkdir_p(app)

        assert_equal [0, ""],
                     call(
                       "cd $HOME/Code/worktrees/backend/feature && bundle exec rake",
                       cwd: app,
                       home: home
                     )
      end
    end

    def test_entering_the_worktree_root_is_allowed
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call(
                       "cd ~/Code/worktrees/backend/feature",
                       cwd: feature,
                       home: home
                     )
      end
    end

    def test_entering_a_regular_directory_is_allowed
      assert_equal [0, ""],
                   call("cd ~/Code/backend/backend && bundle exec rake")
    end

    def test_cd_without_a_path_is_allowed
      assert_equal [0, ""], call("cd")
    end

    def test_cd_without_a_path_does_not_hide_a_later_worktree_transition
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd && cd ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_regular_cd_does_not_hide_a_later_worktree_transition
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd /tmp && cd ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_other_repository_cd_does_not_hide_a_later_worktree_transition
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd ~/Code/worktrees/renovate/job && cd ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_worktree_repository_cd_does_not_hide_a_later_transition
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd ~/Code/worktrees/backend && cd ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_git_pointed_at_a_worktree_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "git -C ~/Code/worktrees/backend/feature status",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_relative_cd_does_not_hide_a_worktree_transition
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd ~/Code/worktrees/backend && cd feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_non_cd_command_with_a_worktree_path_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "printf ~/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_a_regular_command_with_a_relative_cwd_is_allowed
      assert_equal [0, ""], call("printf ready", cwd: "repository")
    end

    def test_entering_a_repository_worktree_directory_is_allowed
      assert_equal [0, ""], call("cd ~/Code/worktrees/backend")
    end

    def test_a_similar_worktree_prefix_is_allowed
      assert_equal [0, ""],
                   call("cd /Users/agent/Code/worktrees-other/backend/feature")
    end

    def test_home_variable_worktree_path_is_blocked
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd $HOME/Code/worktrees/backend/feature",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_worktree_subdirectory_names_the_worktree_root
      with_repositories do |backend, home|
        assert_equal create_worktree(backend, "feature"),
                     call(
                       "cd ~/Code/worktrees/backend/feature/app",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_pulling_the_main_checkout_from_a_linked_worktree_is_blocked
      with_backend_worktree do |feature, home|
        command = "cd ~/Code/backend && git pull -q --ff-only"

        assert_equal main_checkout_blocked(command),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_git_pointed_at_the_main_checkout_from_a_linked_worktree_is_blocked
      with_backend_worktree do |feature, home|
        command = "git -C $HOME/Code/backend status --short"

        assert_equal main_checkout_blocked(command),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_codex_git_pointed_at_the_main_checkout_from_a_worktree_is_blocked
      with_backend_worktree do |feature, home|
        command = "git -C $HOME/Code/backend status --short"

        assert_equal main_checkout_blocked(command),
                     call(command, cwd: feature, home: home, host: "codex")
      end
    end

    def test_git_in_a_main_checkout_subdirectory_is_blocked
      with_backend_worktree do |feature, home|
        FileUtils.mkdir_p("#{home}/Code/backend/app")
        command = "cd ~/Code && cd backend/app && git log"

        assert_equal main_checkout_blocked(command),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_relative_git_directory_resolves_from_the_linked_worktree
      with_backend_worktree do |feature, home|
        command = "git -C ../../../backend log"

        assert_equal main_checkout_blocked(command),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_bare_cd_moves_git_to_the_home_directory
      with_backend_worktree do |feature, home|
        command = "cd && git -C Code/backend log"

        assert_equal main_checkout_blocked(command),
                     call(command, cwd: feature, home: home)
      end
    end

    def test_reading_main_checkout_files_from_a_linked_worktree_is_allowed
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call("cd ~/Code/backend && ls", cwd: feature, home: home)
      end
    end

    def test_git_back_in_the_linked_worktree_is_allowed
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call(
                       "cd ~/Code/backend && cd ~/Code/worktrees/backend/feature && git fetch origin",
                       cwd: feature,
                       home: home
                     )
      end
    end

    def test_git_in_another_repository_from_a_linked_worktree_is_allowed
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call(
                       "git -C ~/Code/renovate status",
                       cwd: feature,
                       home: home
                     )
      end
    end

    def test_git_in_the_main_checkout_from_the_main_checkout_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, ""],
                     call(
                       "git -C ~/Code/backend pull",
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_pi_runs_git_in_the_main_checkout_from_a_linked_worktree
      with_backend_worktree do |feature, home|
        assert_equal [0, ""],
                     call(
                       "git -C ~/Code/backend pull",
                       cwd: feature,
                       home: home,
                       host: "pi"
                     )
      end
    end

    def test_session_repository_worktree_from_a_subdirectory_is_blocked
      with_repositories do |backend, home|
        app = "#{backend}/app"
        FileUtils.mkdir_p(app)

        assert_equal blocked,
                     call(
                       "git -C ~/Code/backend worktree add ~/Code/worktrees/backend/job",
                       cwd: app,
                       home: home
                     )
      end
    end

    def test_worktree_creation_through_the_bash_tool_is_blocked
      assert_equal blocked,
                   call("git worktree add ../feature", tool_name: "Bash")
    end

    private

    def hold_services(home, *paths, state: "#{home}/.local/state")
      directory = "#{state}/agent-worktree"
      FileUtils.mkdir_p(directory)
      roots = paths.to_h { |path| [path, { owners: { "pi-1" => 100 } }] }
      File.write("#{directory}/state.json", JSON.generate(roots: roots))
    end
  end

  class EnterWorktreePolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard.run"
    cover "AgentHooks::Guard::Policies::Worktree.call"
    cover "AgentHooks::Guard::Policies::Worktree.enter"

    def test_entering_a_managed_worktree_by_path_uses_its_name
      with_repositories do |backend, home|
        app = "#{backend}/app"
        FileUtils.mkdir_p(app)

        assert_equal [
                       0,
                       "",
                       {
                         "hookSpecificOutput" => {
                           "hookEventName" => "PreToolUse",
                           "permissionDecision" => "allow",
                           "updatedInput" => {
                             "name" => "job"
                           }
                         }
                       }
                     ],
                     enter_worktree(
                       { path: "../../worktrees/backend/job" },
                       cwd: app,
                       home: home
                     )
      end
    end

    def test_switching_worktrees_by_path_leaves_the_current_one_first
      with_backend_worktree do |feature, home|
        assert_equal [
                       2,
                       "BLOCKED: this session already runs in the worktree #{feature}, and EnterWorktree takes no path outside .claude/worktrees. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"job\"}.\n",
                       nil
                     ],
                     enter_worktree(
                       { path: "~/Code/worktrees/backend/job" },
                       cwd: feature,
                       home: home
                     )
      end
    end

    def test_entering_another_repository_worktree_by_path_uses_cd
      with_repositories do |backend, home|
        target = "#{home}/Code/worktrees/renovate/job"

        assert_equal [
                       2,
                       "BLOCKED: #{target} belongs to renovate, and EnterWorktree enters only this session's repository. Work there with cd #{target}.\n",
                       nil
                     ],
                     enter_worktree(
                       { path: "~/Code/worktrees/renovate/job" },
                       cwd: backend,
                       home: home
                     )
      end
    end

    def test_entering_a_worktree_by_name_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, "", nil],
                     enter_worktree({ name: "job" }, cwd: backend, home: home)
      end
    end

    def test_entering_a_claude_managed_worktree_by_path_is_allowed
      with_repositories do |backend, home|
        assert_equal [0, "", nil],
                     enter_worktree(
                       { path: "#{backend}/.claude/worktrees/job" },
                       cwd: backend,
                       home: home
                     )
      end
    end

    private

    def enter_worktree(input, cwd:, home:)
      Guard.run(
        {
          "hook_event_name" => "PreToolUse",
          "tool_name" => "EnterWorktree",
          "tool_input" => input.transform_keys(&:to_s),
          "cwd" => cwd
        },
        home
      )
    end
  end
end
