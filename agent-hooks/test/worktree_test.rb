require "minitest/autorun"
require "mutant/minitest/coverage"
require "agent_hooks/worktree"
require_relative "support/worktree_harness"

module AgentHooks
  class WorktreeTest < Minitest::Test
    include WorktreeHarness

    cover "AgentHooks::Worktree*"

    WEEK = 7 * 24 * 60 * 60
    FOUR_HOURS = 4 * 60 * 60

    def setup
      setup_worktree_harness
    end

    def teardown
      teardown_worktree_harness
    end

    def test_new_branch_is_created_from_the_origin_default_branch
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "arrow  26", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git"
        )

      destination = "#{@home}/Code/worktrees/backend/arrow--26"
      assert_equal(
        { status: 0, stdout: "#{destination}\n", stderr: "" },
        result
      )
      assert_equal "-C #{main} worktree add -b arrow  26 #{destination} origin/main",
                   git_log.last
      refute_includes git_log, "-C #{main} remote set-head origin --auto"
      assert_empty devenv_log
    end

    def test_existing_branch_is_checked_out_without_a_new_base
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_LOCAL_BRANCH" => "feature"
        )

      destination = "#{@home}/Code/worktrees/backend/feature"
      assert_equal 0, result[:status]
      assert_equal "-C #{main} worktree add #{destination} feature",
                   git_log.last
    end

    def test_branch_only_on_origin_is_checked_out_tracking_it
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          {
            hook_event_name: "WorktreeCreate",
            name: "artifact-sharing",
            cwd: main
          },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_REMOTE_BRANCH" => "artifact-sharing"
        )

      destination = "#{@home}/Code/worktrees/backend/artifact-sharing"
      assert_equal 0, result[:status]
      assert_equal "-C #{main} worktree add --track -b artifact-sharing #{destination} origin/artifact-sharing",
                   git_log.last
    end

    def test_head_is_used_when_origin_has_no_default_branch
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_ORIGIN_STATUS" => "1"
        )

      assert_equal 0, result[:status]
      assert_includes git_log, "-C #{main} remote set-head origin --auto"
      assert_equal "-C #{main} worktree add -b feature #{@home}/Code/worktrees/backend/feature HEAD",
                   git_log.last
    end

    def test_origin_default_branch_is_retried_after_refresh
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_ORIGIN_RECOVER" => "1",
          "GIT_ORIGIN_HEAD" => "refs/remotes/origin/trunk"
        )

      assert_equal 0, result[:status]
      assert_equal [
                     "-C #{main} symbolic-ref --quiet refs/remotes/origin/HEAD"
                   ] * 2,
                   git_log.select { |command| command.include?("symbolic-ref") }
      assert_equal "-C #{main} worktree add -b feature #{@home}/Code/worktrees/backend/feature origin/trunk",
                   git_log.last
    end

    def test_new_branch_starts_from_a_local_default_branch_ahead_of_origin
      main = "#{@home}/Code/hrabags"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_ORIGIN_HEAD" => "refs/remotes/origin/trunk",
          "GIT_ANCESTOR" => "refs/remotes/origin/trunk refs/heads/trunk"
        )

      assert_equal 0, result[:status]
      assert_equal "-C #{main} worktree add -b feature #{@home}/Code/worktrees/hrabags/feature trunk",
                   git_log.last
    end

    def test_missing_repository_is_reported_without_git_noise
      result = nil
      process_output =
        capture_subprocess_io do
          result =
            run_worktree_source(
              {
                hook_event_name: "WorktreeCreate",
                name: "feature",
                cwd: "/missing"
              },
              "GIT_COMMON_STATUS" => "1"
            )
        end

      assert_equal ["", ""], process_output
      assert_equal(
        {
          status: 1,
          stdout: "",
          stderr:
            "Could not find the repository for /missing. Start the session from a repository checkout, then call EnterWorktree with {\"name\":\"feature\"} again.\n"
        },
        result
      )
    end

    def test_pi_missing_repository_error_names_its_available_tool
      result =
        run_worktree_source(
          {
            hook_event_name: "WorktreeCreate",
            host: "pi",
            name: "feature",
            cwd: "/missing"
          },
          "GIT_COMMON_STATUS" => "1"
        )

      assert_equal(
        "Could not find the repository for /missing. Start the session from a repository checkout, then run enter_worktree again.\n",
        result[:stderr]
      )
    end

    def test_repository_is_looked_up_from_the_session_directory
      worktree = managed_root("current")
      outside = "#{@home}/missing"

      [worktree, outside].each do |cwd|
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: cwd },
          "GIT_COMMON_STATUS" => "1"
        )
      end

      lookup = "rev-parse --path-format=absolute --git-common-dir"
      assert_equal ["-C #{worktree} #{lookup}", "-C #{outside} #{lookup}"],
                   git_log
    end

    def test_session_in_a_removed_worktree_enters_another_one
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          {
            hook_event_name: "WorktreeCreate",
            host: "pi",
            name: "feature",
            cwd: "#{@home}/Code/worktrees/backend/removed/app"
          },
          "GIT_COMMON_DIR" => "#{main}/.git"
        )

      assert_equal(
        {
          status: 0,
          stdout: "#{@home}/Code/worktrees/backend/feature\n",
          stderr: ""
        },
        result
      )
      assert_equal "-C #{main} rev-parse --path-format=absolute --git-common-dir",
                   git_log.first
    end

    def test_existing_worktree_is_reused
      main = "#{@home}/Code/backend"
      destination = "#{@home}/Code/worktrees/backend/feature"
      FileUtils.mkdir_p(["#{main}/.git", destination])

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git"
        )

      assert_equal(
        { status: 0, stdout: "#{destination}\n", stderr: "" },
        result
      )
      refute git_log.any? { |command| command.include?("worktree add") }
    end

    def test_directory_held_by_a_similar_branch_name_is_reported
      result = enter_existing("fix-cart", name: "fix/cart", branch: "fix-cart")

      assert_equal(
        {
          status: 1,
          stdout: "",
          stderr:
            "Worktree #{@home}/Code/worktrees/backend/fix-cart holds the branch fix-cart, not fix/cart. Choose a different name.\n"
        },
        result
      )
    end

    {
      "its_branch" => %w[fix/cart fix/cart],
      "its_branch_during_a_rebase" => ["fix/cart", ""],
      "its_directory" => %w[fix-cart fix/cart]
    }.each do |form, (name, branch)|
      define_method("test_existing_worktree_is_reused_by_#{form}") do
        result = enter_existing("fix-cart", name: name, branch: branch)

        assert_equal(
          {
            status: 0,
            stdout: "#{@home}/Code/worktrees/backend/fix-cart\n",
            stderr: ""
          },
          result
        )
      end
    end

    def test_existing_path_from_another_repository_is_reported
      main = "#{@home}/Code/backend"
      destination = "#{@home}/Code/worktrees/backend/feature"
      FileUtils.mkdir_p(["#{main}/.git", destination])

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_EXISTING_DESTINATION" => destination,
          "GIT_EXISTING_COMMON_DIR" => "#{@home}/Code/other/.git"
        )

      assert_equal existing_path_error(main, destination), result
    end

    def test_existing_non_worktree_path_is_reported
      main = "#{@home}/Code/backend"
      destination = "#{@home}/Code/worktrees/backend/feature"
      FileUtils.mkdir_p(["#{main}/.git", destination])

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_EXISTING_DESTINATION" => destination,
          "GIT_EXISTING_COMMON_STATUS" => "1"
        )

      assert_equal existing_path_error(main, destination), result
    end

    def test_git_creation_failure_is_returned
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "GIT_WORKTREE_STATUS" => "1"
        )

      assert_equal(
        { status: 1, stdout: "", stderr: "worktree failed\n" },
        result
      )
    end

    def test_devenv_allow_failure_warns_but_keeps_the_created_worktree
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result = nil
      process_output =
        capture_subprocess_io do
          result =
            run_worktree_source(
              { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
              "GIT_COMMON_DIR" => "#{main}/.git",
              "CREATE_DEVENV_NIX" => "1",
              "DEVENV_ALLOW_STATUS" => "1"
            )
        end

      destination = "#{@home}/Code/worktrees/backend/feature"
      assert_equal ["", ""], process_output
      assert_equal 0, result[:status]
      assert_equal "#{destination}\n", result[:stdout]
      assert_equal "allow command failed\ndevenv allow failed for #{destination}; run it there before using devenv.\n",
                   result[:stderr]
      assert_equal ["#{destination} allow"], devenv_log
    end

    def test_devenv_allow_runs_in_the_created_worktree
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")

      result =
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: "feature", cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "CREATE_DEVENV_NIX" => "1"
        )

      destination = "#{@home}/Code/worktrees/backend/feature"
      assert_equal(
        { status: 0, stdout: "#{destination}\n", stderr: "" },
        result
      )
      assert_equal ["#{destination} allow"], devenv_log
    end

    def test_parallel_worktree_creations_keep_every_devenv_allow
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p("#{main}/.git")
      trust = "#{@tmp}/allowed"

      concurrently("one", "two") do |name|
        run_worktree_source(
          { hook_event_name: "WorktreeCreate", name: name, cwd: main },
          "GIT_COMMON_DIR" => "#{main}/.git",
          "CREATE_DEVENV_NIX" => "1",
          "DEVENV_TRUST" => trust
        )
      end

      assert_equal(
        %W[
          #{@home}/Code/worktrees/backend/one
          #{@home}/Code/worktrees/backend/two
        ],
        File.readlines(trust, chomp: true).sort
      )
    end

    def test_codex_keeps_the_lease_when_shutdown_fails
      root = managed_root
      post("one", root, "devenv up -d", host: "codex", success: true)
      post("one", root, "devenv down", host: "codex", success: false)
      finish("one")

      assert_equal ["#{root} down"], devenv_log
    end

    def test_codex_claims_no_services_without_a_result
      root = managed_root
      post("one", root, "devenv up -d", host: "codex")
      finish("one")

      assert_empty devenv_log
    end

    def test_codex_claims_no_services_when_the_result_is_text
      root = managed_root
      post("one", root, "devenv up -d", host: "codex", success: "false")
      finish("one")

      assert_empty devenv_log
    end

    def test_a_status_command_keeps_the_lease_after_startup
      root = managed_root
      post("one", root, "devenv up -d && devenv processes list", host: "claude")
      finish("one")

      assert_equal ["#{root} down"], devenv_log
    end

    def test_successful_devenv_start_is_owned_by_the_session
      root = managed_root
      observe("one", root, at: 1)

      finished = finish("one", at: 2)
      retried = heartbeat("other", at: 3)

      assert_equal "", finished[:stderr]
      assert_equal "", retried[:stderr]
      assert_includes git_log, "-C #{root} rev-parse --show-toplevel"
      assert_equal ["#{root} down"], devenv_log
    end

    {
      "with an assignment" => "FOO=1 devenv up -d",
      "on a later line" => "true\ndevenv up -d",
      "in an inline shell script" => "bash -c 'devenv up -d'",
      "through devenv shell" => "devenv shell -- devenv up -d",
      "with devenv processes" => "devenv processes up -d"
    }.each do |form, command|
      define_method("test_devenv_started_#{form}_stops_with_the_session") do
        root = managed_root

        post("one", root, command, at: 1)
        finish("one", at: 2)

        assert_equal ["#{root} down"], devenv_log
      end
    end

    {
      "pi_which_reports_the_directory_before_cd" => "feature",
      "claude_code_which_reports_the_directory_after_cd" => "other"
    }.each do |host, reported|
      define_method("test_devenv_started_after_cd_stops_there_in_#{host}") do
        managed_root("feature")
        other = managed_root("other")

        post(
          "one",
          managed_root(reported),
          "cd ../other && devenv up -d",
          at: 1,
          extra: {
            "GIT_ROOT" => ""
          }
        )
        finish("one", at: 2)

        assert_equal ["#{other} down"], devenv_log
      end
    end

    def test_a_relative_cd_already_reported_as_entered_is_not_applied_twice
      root = managed_root

      post(
        "one",
        root,
        "cd feature && devenv up -d",
        at: 1,
        extra: {
          "GIT_ROOT" => ""
        }
      )
      finish("one", at: 2)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_every_worktree_started_by_one_command_stops
      one = managed_root("one")
      two = managed_root("two")

      post(
        "session",
        one,
        "devenv up -d; cd #{two} && devenv up -d",
        at: 1,
        extra: {
          "GIT_ROOT" => ""
        }
      )
      finish("session", at: 2)

      assert_equal ["#{one} down", "#{two} down"], devenv_log
    end

    {
      "a message that mentions devenv up" => "git commit -m 'x; devenv up'",
      "another devenv command" => "devenv build",
      "another processes command" => "devenv processes list"
    }.each do |form, command|
      define_method("test_#{form}_does_not_claim_a_worktree") do
        root = managed_root

        post("one", root, command, at: 1)
        finish("one", at: 2)

        assert_empty devenv_log
      end
    end

    def test_a_start_in_the_main_checkout_does_not_hide_one_in_a_worktree
      root = managed_root
      main = "#{@home}/Code/backend"
      FileUtils.mkdir_p(main)

      post(
        "one",
        main,
        "devenv up -d; cd #{root} && devenv up -d",
        at: 1,
        extra: {
          "GIT_ROOT" => ""
        }
      )
      finish("one", at: 2)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_devenv_started_after_a_cd_from_home_stops_there
      root = managed_root("feature")

      post(
        "one",
        managed_root("other"),
        "cd ~/Code/worktrees/backend/feature && devenv up -d",
        at: 1,
        extra: {
          "GIT_ROOT" => ""
        }
      )
      finish("one", at: 2)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_devenv_start_without_a_reported_directory_is_not_owned
      result = post("one", nil, "devenv up -d", at: 1)
      finish("one", at: 2)

      assert_equal [0, ""], result.values_at(:status, :stderr)
      assert_empty devenv_log
    end

    def test_only_commands_naming_devenv_pay_for_shell_parsing
      root = managed_root

      parsed =
        logging_shfmt do
          post("one", root, "git status", at: 1)
          post("one", root, "devenv build", at: 2)
        end

      assert_equal ["devenv build"], parsed
    end

    def test_main_checkout_devenv_is_not_owned
      root = "#{@home}/Code/backend"
      FileUtils.mkdir_p(root)

      observe("one", root, at: 1)
      finish("one", at: 2)

      assert_empty devenv_log
    end

    def test_stopping_untracked_services_requires_no_cleanup
      root = managed_root
      result = post("one", root, "devenv down")
      finish("one")

      assert_equal [0, ""], result.values_at(:status, :stderr)
      assert_empty devenv_log
    end

    def test_explicit_stop_clears_the_last_owners_lease
      root = managed_root
      observe("one", root, at: 1)
      post("one", root, "devenv down", at: 2)
      finish("one", at: 3)

      assert_empty devenv_log
    end

    {
      "with a marker" => "devenv down && echo agent-ok",
      "after a cd" => "cd . && devenv down",
      "in a subshell" => "git status; (devenv down)",
      "in a group" => "{ git status; devenv down; }",
      "in an inline shell script" => "bash -c 'devenv down'",
      "through devenv shell" => "devenv shell -- devenv down"
    }.each do |form, command|
      define_method("test_a_proven_stop_#{form}_clears_the_lease") do
        root = managed_root
        observe("one", root, at: 1)
        post("one", root, command, at: 2)
        finish("one", at: 3)

        assert_empty devenv_log
      end
    end

    {
      "piped into tail" => "devenv down 2>&1 | tail -5",
      "before another command" => "devenv down; git status",
      "before a bare redirect" => "devenv down; > /dev/null",
      "with failure ignored" => "devenv down || true",
      "with failure expected" => "! devenv down",
      "in the background" => "devenv down &",
      "inside a condition" => "if devenv down; then git status; fi",
      "in a masked inline script" => "bash -c 'devenv down' | tail -5"
    }.each do |form, command|
      define_method("test_an_unproven_stop_#{form}_keeps_the_lease") do
        root = managed_root
        observe("one", root, at: 1)
        post("one", root, command, at: 2)
        finish("one", at: 3)

        assert_equal ["#{root} down"], devenv_log
      end
    end

    def test_a_stop_inside_a_script_keeps_the_lease
      root = managed_root
      File.write("#{root}/devenv-stop.sh", "devenv down\n")
      observe("one", root, at: 1)
      post("one", root, "./devenv-stop.sh", at: 2)
      finish("one", at: 3)

      assert_equal ["#{root} down"], devenv_log
    end

    {
      "background_tool_call_keeps_the_lease" => [true, %w[down]],
      "foreground_tool_call_clears_the_lease" => [false, []]
    }.each do |outcome, (background, cleanup)|
      define_method("test_a_stop_in_a_#{outcome}") do
        root = managed_root
        observe("one", root, at: 1)
        run_worktree_source(
          {
            hook_event_name: "PostToolUse",
            session_id: "one",
            cwd: root,
            tool_input: {
              command: "devenv down",
              run_in_background: background
            }
          },
          now: 2
        )
        finish("one", at: 3)

        assert_equal cleanup, devenv_log.map { |line| line.split.last }
      end
    end

    def test_stopping_processes_leaves_the_process_manager_for_cleanup
      root = managed_root
      observe("one", root, at: 1)
      post("one", root, "devenv processes stop", at: 2)
      finish("one", at: 3)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_an_owner_who_joins_during_a_stop_keeps_their_lease
      root = managed_root
      observe("one", root, at: 1)
      observe("two", root, at: 2)
      post("one", root, "devenv down", at: 3)

      finish("one", at: 4)
      assert_empty devenv_log

      finish("two", at: 5)
      assert_equal ["#{root} down"], devenv_log
    end

    def test_shared_worktree_stops_after_its_last_owner_leaves
      root = managed_root
      observe("one", root, at: 1)
      observe("two", root, at: 2)

      finish("one", at: 3)
      assert_empty devenv_log

      finish("two", at: 4)
      assert_equal ["#{root} down"], devenv_log
    end

    def test_concurrent_sessions_keep_ownership_of_their_own_worktrees
      first = managed_root("one")
      second = managed_root("two")
      concurrently(["one", first], ["two", second]) do |session, root|
        post(
          session,
          root,
          "devenv up",
          at: 1,
          extra: {
            "GIT_ROOT_DELAY" => "0.2"
          }
        )
      end

      finish("one", at: 2)
      finish("two", at: 3)

      assert_equal ["#{first} down", "#{second} down"].sort, devenv_log.sort
    end

    def test_repeated_start_by_one_session_has_one_ownership
      root = managed_root
      observe("one", root, at: 1)
      observe("one", root, at: 2)

      finish("one", at: 3)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_non_devenv_result_refreshes_existing_ownership
      root = managed_root
      observe("one", root, at: 1)

      post("one", root, "git status", at: WEEK)
      heartbeat("other", at: WEEK + 2)

      assert_empty devenv_log
    end

    def test_non_devenv_result_does_not_claim_a_worktree
      root = managed_root

      post("one", root, "git status", at: 1)
      finish("one", at: 2)

      assert_empty devenv_log
    end

    def test_failed_root_lookup_does_not_claim_a_worktree
      root = managed_root

      result =
        post(
          "one",
          root,
          "devenv up",
          at: 1,
          extra: {
            "GIT_ROOT_STATUS" => "1"
          }
        )
      finish("one", at: 2)

      assert_equal 0, result[:status]
      assert_empty devenv_log
    end

    def test_post_tool_use_expires_other_idle_owners
      old_root = managed_root("old")
      active_root = managed_root("active")
      observe("old", old_root, at: 5 * WEEK)
      observe("active", active_root, at: 10 * WEEK)

      post("active", active_root, "git status", at: 10 * WEEK + 2)

      assert_equal ["#{old_root} down"], devenv_log
    end

    def test_post_tool_use_preserves_other_recent_owners
      root = managed_root
      observe("recent", root, at: 10 * WEEK - 1)
      observe("active", root, at: 10 * WEEK)

      post("active", root, "git status", at: 10 * WEEK + 1)
      finish("active", at: 10 * WEEK + 2)

      assert_empty devenv_log
    end

    def test_current_owner_is_refreshed_before_expiry
      root = managed_root
      observe("one", root, at: 1)

      heartbeat("one", at: WEEK + 2)

      assert_empty devenv_log
    end

    def test_expired_owner_is_removed_without_stopping_an_active_owner
      root = managed_root
      observe("old", root, at: 1)
      observe("active", root, at: 2)

      heartbeat("active", at: WEEK + 2)
      finish("active", at: WEEK + 3)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_expired_last_owner_stops_devenv
      root = managed_root
      started_at = 10 * WEEK
      observe("old", root, at: started_at)

      heartbeat("new", at: started_at + WEEK + 2)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_stop_interrupted_with_the_hook_is_retried
      root = managed_root
      observe("one", root, at: 1)

      hook =
        fork { finish("one", at: 2, extra: { "DEVENV_DOWN_RESULT" => "hang" }) }
      500.times { devenv_log.empty? ? sleep(0.01) : break }
      Process.kill("KILL", hook)
      Process.wait(hook)
      heartbeat("other", at: 3)

      assert_equal ["#{root} down"] * 2, devenv_log
    end

    def test_failed_stop_remains_pending_and_retries
      root = managed_root
      observe("one", root, at: 1)

      first = finish("one", at: 2, extra: { "DEVENV_DOWN_RESULT" => "failure" })
      second =
        heartbeat("other", at: 3, extra: { "DEVENV_DOWN_RESULT" => "failure" })
      third =
        post(
          "other",
          root,
          "git status",
          at: 4,
          extra: {
            "DEVENV_DOWN_RESULT" => "failure"
          }
        )

      message =
        "Failed to stop devenv processes for #{root}: process manager failed\n"
      assert_equal message, first[:stderr]
      assert_equal message, second[:stderr]
      assert_equal message, third[:stderr]

      heartbeat("other", at: 5)
      assert_equal ["#{root} down"] * 4, devenv_log
    end

    def test_already_stopped_devenv_clears_pending_cleanup
      root = managed_root
      observe("one", root, at: 1)

      finish("one", at: 2, extra: { "DEVENV_DOWN_RESULT" => "missing" })
      heartbeat("other", at: 3)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_missing_worktree_clears_pending_cleanup
      root = managed_root
      observe("one", root, at: 1)
      FileUtils.rm_rf(root)

      finish("one", at: 2)
      FileUtils.mkdir_p(root)
      heartbeat("other", at: 3)

      assert_empty devenv_log
    end

    def test_legacy_ownership_state_is_migrated
      root = managed_root
      write_legacy_state(
        "sessions" => {
          "one" => [root]
        },
        "roots" => {
          root => ["one"]
        },
        "seen" => {
          "one" => 1
        }
      )

      finish("one", at: 2)

      assert_equal ["#{root} down"], devenv_log
    end

    def test_legacy_timestamp_keeps_recent_ownership_active
      root = managed_root
      write_legacy_state(
        "sessions" => {
          "one" => [root]
        },
        "roots" => {
          root => ["one"]
        },
        "seen" => {
          "one" => WEEK
        }
      )

      heartbeat("other", at: WEEK + 2)
      assert_empty devenv_log

      finish("one", at: WEEK + 3)
      assert_equal ["#{root} down"], devenv_log
    end

    def test_lifecycle_events_return_success
      root = managed_root

      started = observe("one", root, at: 1)
      refreshed = heartbeat("one", at: 2)
      finished = finish("one", at: 3)

      assert_equal 0, started[:status]
      assert_equal 0, refreshed[:status]
      assert_equal 0, finished[:status]
    end

    def test_non_bash_post_tool_use_refreshes_existing_ownership
      root = managed_root
      observe("one", root, at: 1)

      result =
        run_worktree_source(
          {
            hook_event_name: "PostToolUse",
            session_id: "one",
            tool_input: {
              path: "/tmp/file"
            }
          },
          now: Time.at(WEEK)
        )
      heartbeat("other", at: WEEK + 2)

      assert_equal 0, result[:status]
      assert_empty devenv_log
    end

    def test_post_tool_use_without_an_identifier_is_ignored
      result =
        run_worktree_source(
          {
            hook_event_name: "PostToolUse",
            tool_input: {
              command: "devenv up"
            },
            cwd: managed_root
          }
        )

      assert_equal({ status: 0, stdout: "", stderr: "" }, result)
      refute File.exist?(state_file)
    end

    def test_heartbeat_without_an_identifier_is_ignored
      result = run_worktree_source({ hook_event_name: "Heartbeat" })

      assert_equal({ status: 0, stdout: "", stderr: "" }, result)
      refute File.exist?(state_file)
    end

    def test_session_end_without_an_identifier_is_ignored
      result = run_worktree_source({ hook_event_name: "SessionEnd" })

      assert_equal({ status: 0, stdout: "", stderr: "" }, result)
      refute File.exist?(state_file)
    end

    def test_session_start_refreshes_existing_ownership
      root = managed_root
      observe("one", root, at: 1)

      lifecycle("SessionStart", "one", at: WEEK)
      heartbeat("other", at: WEEK + 2)

      assert_empty devenv_log
    end

    def test_user_prompt_refreshes_existing_ownership
      root = managed_root
      observe("one", root, at: 1)

      lifecycle("UserPromptSubmit", "one", at: WEEK)
      heartbeat("other", at: WEEK + 2)

      assert_empty devenv_log
    end

    def test_home_state_directory_is_used_without_xdg_state
      result =
        run_worktree_source(
          { hook_event_name: "Heartbeat", session_id: "one" },
          xdg_state: false
        )

      directory = "#{@home}/.local/state/agent-worktree"
      assert_equal 0, result[:status]
      assert File.file?("#{directory}/state.json")
      refute File.exist?("#{@tmp}/HOME/.local/state/agent-worktree/state.json")
      assert_equal 0o600, File.stat("#{directory}/lock").mode & 0o777
    end

    def test_unknown_event_has_no_effect
      result =
        run_worktree_source({ hook_event_name: "Unknown", session_id: "one" })

      assert_equal({ status: 0, stdout: "", stderr: "" }, result)
      refute File.exist?(state_file)
    end

    def test_claude_session_in_a_managed_worktree_is_a_review_target
      root = managed_root
      lifecycle("UserPromptSubmit", "claude", cwd: root, at: 1)

      assert_equal [root], review_roots(at: 2)
    end

    def test_pi_session_in_a_managed_worktree_is_a_review_target
      root = managed_root
      heartbeat("pi-42", cwd: root, at: 1)

      assert_equal [root], review_roots(at: 2)
    end

    def test_tool_use_below_the_worktree_root_targets_the_root
      root = managed_root
      post("one", "#{root}/app/models", "git status", at: 1)

      assert_equal [root], review_roots(at: 2)
    end

    def test_review_target_names_the_socket_derived_from_its_root
      root = managed_root
      heartbeat("one", cwd: root, at: 1)

      result = review_targets(at: 2)

      socket =
        "#{@state}/agent-nvim/#{Digest::SHA256.hexdigest(root)[0, 16]}.sock"
      assert_equal(
        { status: 0, stdout: "#{socket}\t#{root}\tworking\n", stderr: "" },
        result
      )
    end

    def test_tool_result_tells_the_review_pane_the_agent_is_working
      root = managed_root
      open_review_pane(root)

      post("one", "#{root}/app", "git status")

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_review_pane_replies_stay_out_of_the_hook_output
      root = managed_root
      open_review_pane(root)

      output =
        capture_subprocess_io do
          heartbeat("one", cwd: root)
          Process.waitall
        end

      assert_equal ["", ""], output
    end

    def test_prompt_tells_the_review_pane_the_agent_is_working
      root = managed_root
      open_review_pane(root)

      lifecycle("UserPromptSubmit", "one", cwd: root)

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_pi_activity_tells_the_review_pane_the_agent_is_working
      root = managed_root
      open_review_pane(root)

      heartbeat("pi-1", cwd: root)

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_finished_response_tells_the_review_pane_the_agent_is_idle
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      lifecycle("Stop", "one", cwd: root)

      assert_equal ["idle"], review_pane_updates(root)
      assert_equal ["#{root}\tidle"], review_statuses
    end

    def test_failed_response_tells_the_review_pane_the_agent_is_idle
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      lifecycle("StopFailure", "one", cwd: root)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_interrupted_response_tells_the_review_pane_the_agent_is_idle
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      lifecycle("Interrupt", "one", cwd: root)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_permission_prompt_tells_the_review_pane_the_agent_waits_for_you
      root = managed_root
      open_review_pane(root)

      notification("one", "permission_prompt", cwd: root)

      assert_equal ["waiting"], review_pane_updates(root)
      assert_equal ["#{root}\twaiting"], review_statuses
    end

    def test_idle_prompt_tells_the_review_pane_the_agent_is_idle
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      notification("one", "idle_prompt", cwd: root)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_other_notifications_leave_the_status_alone
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      notification("one", "auth_success", cwd: root)

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_session_start_reports_a_new_session_as_idle
      root = managed_root
      open_review_pane(root)

      lifecycle("SessionStart", "one", cwd: root)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_session_start_keeps_the_status_of_a_resumed_session
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      lifecycle("SessionStart", "one", cwd: root)

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_activity_outside_the_worktree_updates_its_review_pane
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      lifecycle("Stop", "one", cwd: "#{@home}/Code/backend")

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_ended_session_clears_the_status_in_the_review_pane
      root = managed_root
      heartbeat("one", cwd: root)
      open_review_pane(root)

      finish("one")

      assert_equal [""], review_pane_updates(root)
    end

    def test_ended_session_keeps_the_status_of_another_session_in_the_review_pane
      root = managed_root
      heartbeat("one", cwd: root, at: 1)
      heartbeat("two", cwd: root, at: 2)
      open_review_pane(root)

      finish("one", at: 3)

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_ended_session_uses_the_most_recent_remaining_status
      root = managed_root
      heartbeat("ending", cwd: root, at: 1)
      heartbeat("older", cwd: root, at: 2)
      lifecycle("Stop", "newest", cwd: root, at: 4)
      heartbeat("middle", cwd: root, at: 3)
      open_review_pane(root)

      finish("ending", at: 5)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_ended_session_ignores_an_expired_remaining_session
      root = managed_root
      heartbeat("old", cwd: root, at: 2)
      heartbeat("ending", cwd: root, at: 14_402)
      open_review_pane(root)

      finish("ending", at: 14_403)

      assert_equal [""], review_pane_updates(root)
    end

    def test_ended_session_uses_idle_for_a_remaining_legacy_session
      root = managed_root
      heartbeat("ending", cwd: root, at: 1)
      heartbeat("legacy", cwd: root, at: 2)
      state = JSON.parse(File.read(state_file))
      state.fetch("presence").fetch("legacy").delete("status")
      File.write(state_file, JSON.generate(state))
      open_review_pane(root)

      finish("ending", at: 3)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_ended_session_ignores_another_worktree_with_the_same_prefix
      root = managed_root("one")
      heartbeat("ending", cwd: root, at: 1)
      lifecycle("Stop", "other", cwd: managed_root("one-more"), at: 2)
      open_review_pane(root)

      finish("ending", at: 3)

      assert_equal [""], review_pane_updates(root)
    end

    def test_events_before_the_review_pane_opens_send_nothing
      root = managed_root

      heartbeat("one", cwd: root)
      open_review_pane(root)
      lifecycle("Stop", "one", cwd: root)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_session_end_before_the_review_pane_opens_sends_nothing
      root = managed_root

      heartbeat("one", cwd: root)
      finish("one")
      open_review_pane(root)
      heartbeat("two", cwd: root)

      assert_equal ["working"], review_pane_updates(root)
    end

    def test_session_in_a_main_checkout_has_no_review_pane_to_update
      result = lifecycle("Stop", "one", cwd: "#{@home}/Code/backend")

      assert_equal({ status: 0, stdout: "", stderr: "" }, result)
    end

    def test_session_recorded_before_statuses_existed_counts_as_idle
      root = managed_root
      heartbeat("one", cwd: root, at: 1)
      state = JSON.parse(File.read(state_file))
      state.fetch("presence").fetch("one").delete("status")
      File.write(state_file, JSON.generate(state))

      assert_equal ["#{root}\tidle"], review_statuses(at: 2)

      open_review_pane(root)
      lifecycle("SessionStart", "one", cwd: root, at: 3)

      assert_equal ["idle"], review_pane_updates(root)
    end

    def test_review_targets_list_the_most_recently_active_worktree_first
      older = managed_root("older")
      newer = managed_root("newer")
      heartbeat("one", cwd: older, at: 1)
      heartbeat("two", cwd: newer, at: 2)

      assert_equal [newer, older], review_roots(at: 3)
    end

    def test_no_session_means_no_review_target
      assert_equal({ status: 0, stdout: "", stderr: "" }, review_targets)
    end

    def test_sessions_sharing_a_worktree_make_one_review_target
      root = managed_root
      heartbeat("one", cwd: root, at: 1)
      lifecycle("Stop", "two", cwd: root, at: 2)

      assert_equal ["#{root}\tidle"], review_statuses(at: 3)
    end

    def test_session_in_a_main_checkout_is_not_a_review_target
      FileUtils.mkdir_p("#{@home}/Code/worktrees/backend")
      heartbeat("one", cwd: "#{@home}/Code/backend", at: 1)
      heartbeat("two", cwd: "#{@home}/Code/worktrees/backend", at: 1)

      assert_empty review_roots(at: 2)
    end

    def test_subagent_worktree_leaves_the_session_in_its_own_worktree
      root = managed_root
      subagent = managed_root("agent-a274b7be4175da566")
      heartbeat("one", cwd: root, at: 1)

      heartbeat("one", cwd: subagent, at: 2)

      assert_equal [root], review_roots(at: 3)
    end

    def test_worktree_named_like_a_subagent_prefix_is_a_review_target
      root = managed_root("agent-a274b7be4175da566-notes")
      heartbeat("one", cwd: root, at: 1)

      assert_equal [root], review_roots(at: 2)
    end

    def test_session_that_moved_targets_its_latest_worktree
      first = managed_root("first")
      second = managed_root("second")
      heartbeat("one", cwd: first, at: 1)

      heartbeat("one", cwd: second, at: 2)

      assert_equal [second], review_roots(at: 3)
    end

    def test_ended_session_is_not_a_review_target
      heartbeat("one", cwd: managed_root, at: 1)

      finish("one", at: 2)

      assert_empty review_roots(at: 3)
    end

    def test_session_ended_after_tool_use_is_not_a_review_target
      post("one", managed_root, "git status", at: 1)

      finish("one", at: 2)

      assert_empty review_roots(at: 3)
    end

    def test_session_idle_for_four_hours_is_still_a_review_target
      root = managed_root
      heartbeat("one", cwd: root, at: 1)

      assert_equal [root], review_roots(at: 1 + FOUR_HOURS)
    end

    def test_session_idle_past_four_hours_is_not_a_review_target
      heartbeat("one", cwd: managed_root, at: 1)

      assert_empty review_roots(at: 2 + FOUR_HOURS)
    end

    def test_activity_outside_the_worktree_keeps_the_session_a_review_target
      root = managed_root
      heartbeat("one", cwd: root, at: 1)

      heartbeat("one", cwd: "#{@home}/Code/dotfiles", at: 1 + FOUR_HOURS)

      assert_equal [root], review_roots(at: 2 + FOUR_HOURS)
    end

    def test_activity_forgets_sessions_idle_past_four_hours
      heartbeat("idle", cwd: managed_root("idle"), at: 1)
      heartbeat("recent", cwd: managed_root("recent"), at: 2)

      heartbeat("active", at: 2 + FOUR_HOURS)

      assert_equal ["recent"],
                   JSON.parse(File.read(state_file)).fetch("presence").keys
    end

    def test_removed_worktree_is_not_a_review_target
      root = managed_root
      heartbeat("one", cwd: root, at: 1)

      FileUtils.rm_rf(root)

      assert_empty review_roots(at: 2)
    end

    def test_only_worktrees_of_the_current_repository_are_offered
      backend = managed_root("feature")
      frontend = "#{@home}/Code/worktrees/frontend/feature"
      FileUtils.mkdir_p(frontend)
      heartbeat("one", cwd: backend, at: 1)
      heartbeat("two", cwd: frontend, at: 2)

      assert_equal [backend], review_roots(at: 3)
      assert_includes git_log,
                      "-C #{@tmp} rev-parse --path-format=absolute --git-common-dir"
    end

    def test_a_repository_without_targets_offers_none
      heartbeat("one", cwd: managed_root("feature"), at: 1)

      roots =
        review_roots(
          at: 2,
          extra: {
            "GIT_COMMON_DIR" => "#{@home}/Code/frontend/.git"
          }
        )

      assert_empty roots
    end

    def test_a_repository_sharing_a_name_prefix_offers_none
      heartbeat("one", cwd: managed_root("feature"), at: 1)

      roots =
        review_roots(
          at: 2,
          extra: {
            "GIT_COMMON_DIR" => "#{@home}/Code/back/.git"
          }
        )

      assert_empty roots
    end

    def test_every_target_is_offered_outside_a_repository
      backend = managed_root("feature")
      frontend = "#{@home}/Code/worktrees/frontend/feature"
      FileUtils.mkdir_p(frontend)
      heartbeat("one", cwd: backend, at: 1)
      heartbeat("two", cwd: frontend, at: 2)

      assert_equal [frontend, backend],
                   review_roots(at: 3, extra: { "GIT_COMMON_STATUS" => "1" })
    end

    def test_explicit_directory_targets_its_repository_root
      checkout = "#{@home}/Code/dotfiles"
      FileUtils.mkdir_p("#{checkout}/modules")

      result =
        review_targets(
          root: "#{checkout}/modules",
          extra: {
            "GIT_ROOT" => checkout
          }
        )

      socket =
        "#{@state}/agent-nvim/#{Digest::SHA256.hexdigest(checkout)[0, 16]}.sock"
      assert_equal "#{socket}\t#{checkout}\t\n", result[:stdout]
      assert_includes git_log,
                      "-C #{checkout}/modules rev-parse --show-toplevel"
    end

    def test_explicit_directory_outside_a_repository_targets_itself
      directory = "#{@home}/notes"
      FileUtils.mkdir_p(directory)

      roots =
        review_roots(
          root: directory,
          extra: {
            "GIT_ROOT" => "not a repository",
            "GIT_ROOT_STATUS" => "128"
          }
        )

      assert_equal [directory], roots
    end

    def test_explicit_directory_wins_over_active_sessions
      heartbeat("one", cwd: managed_root, at: 1)
      checkout = "#{@home}/Code/dotfiles"
      FileUtils.mkdir_p(checkout)

      roots = review_roots(root: checkout, extra: { "GIT_ROOT" => checkout })

      assert_equal [checkout], roots
    end

    def test_missing_explicit_directory_is_rejected
      result = review_targets(root: "#{@home}/missing")

      assert_equal(
        {
          status: 1,
          stdout: "",
          stderr: "No directory at #{@home}/missing.\n"
        },
        result
      )
    end

    private

    def enter_existing(directory, name:, branch:)
      managed_root(directory)
      run_worktree_source(
        {
          hook_event_name: "WorktreeCreate",
          name: name,
          cwd: "#{@home}/Code/worktrees/backend/#{directory}"
        },
        "GIT_COMMON_DIR" => "#{@home}/Code/backend/.git",
        "GIT_CURRENT_BRANCH" => branch
      )
    end

    def logging_shfmt
      path = ENV.fetch("PATH")
      log = "#{@tmp}/shfmt.log"
      File.write("#{@tmp}/shfmt", <<~SH)
        #!/bin/sh
        { cat; echo; } >> "#{log}"
        echo '{}'
      SH
      FileUtils.chmod(0o755, "#{@tmp}/shfmt")
      ENV["PATH"] = "#{@tmp}:#{path}"
      yield
      File.readlines(log, chomp: true)
    ensure
      ENV["PATH"] = path
    end

    def review_targets(root: nil, at: Time.now.to_i, extra: {})
      run_worktree_source(
        { hook_event_name: "ReviewTargets", cwd: @tmp, root: root },
        { "GIT_COMMON_DIR" => "#{@home}/Code/backend/.git" }.merge(extra),
        now: Time.at(at)
      )
    end

    def review_roots(**options)
      review_targets(**options)
        .fetch(:stdout)
        .lines(chomp: true)
        .map { |line| line.split("\t")[1] }
    end

    def review_statuses(**options)
      review_targets(**options)
        .fetch(:stdout)
        .lines(chomp: true)
        .map { |line| line.split("\t", 2).last }
    end

    def notification(session, type, cwd:)
      run_worktree_source(
        {
          hook_event_name: "Notification",
          session_id: session,
          notification_type: type,
          cwd: cwd
        }
      )
    end

    def existing_path_error(main, destination)
      {
        status: 1,
        stdout: "",
        stderr:
          "Worktree path exists but is not registered with #{main}: #{destination}. Choose a different name.\n"
      }
    end

    def observe(session, root, at: Time.now.to_i)
      run_worktree_source(
        {
          hook_event_name: "PostToolUse",
          session_id: session,
          cwd: root,
          tool_input: {
            command: "devenv up -d"
          }
        },
        { "GIT_ROOT" => root },
        now: Time.at(at)
      )
    end

    def post(session, root, command, at: Time.now.to_i, extra: {}, **event)
      run_worktree_source(
        {
          **event,
          hook_event_name: "PostToolUse",
          session_id: session,
          cwd: root,
          tool_input: {
            command: command
          }
        },
        { "GIT_ROOT" => root }.merge(extra),
        now: Time.at(at)
      )
    end

    def heartbeat(session, cwd: nil, at: Time.now.to_i, extra: {})
      run_worktree_source(
        { hook_event_name: "Heartbeat", session_id: session, cwd: cwd }.compact,
        extra,
        now: Time.at(at)
      )
    end

    def lifecycle(name, session, cwd: nil, at: Time.now.to_i)
      run_worktree_source(
        { hook_event_name: name, session_id: session, cwd: cwd }.compact,
        now: Time.at(at)
      )
    end

    def state_file
      "#{@state}/agent-worktree/state.json"
    end

    def finish(session, at: Time.now.to_i, extra: {})
      run_worktree_source(
        { hook_event_name: "SessionEnd", session_id: session },
        extra,
        now: Time.at(at)
      )
    end
  end
end
