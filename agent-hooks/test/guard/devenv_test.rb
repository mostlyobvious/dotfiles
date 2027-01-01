require_relative "../support/guard_helpers"

module AgentHooks
  class DevenvPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Devenv*"
    cover "AgentHooks::Guard::Facts.observe"
    cover "AgentHooks::Guard::Facts.devenv_roots"

    {
      "a_co_owner" => %w[one two],
      "a_non_owner" => %w[two]
    }.each do |caller, owners|
      define_method("test_#{caller}_cannot_stop_services") do
        with_worktree do |root, home|
          service_owners(home, root, *owners)

          assert_equal(
            [
              2,
              "BLOCKED: another session owns services in #{File.realpath(root)}.\n"
            ],
            call("devenv down", cwd: root, home: home, session_id: "one")
          )
        end
      end
    end

    def test_the_last_owner_can_stop_services
      with_worktree do |root, home|
        service_owners(home, root, "one")

        assert_equal [0, ""],
                     call(
                       "devenv down",
                       cwd: root,
                       home: home,
                       session_id: "one"
                     )
      end
    end

    def test_an_anonymous_caller_cannot_stop_owned_services
      with_worktree do |root, home|
        service_owners(home, root, "one")

        assert_equal 2, call("devenv down", cwd: root, home: home).first
      end
    end

    def test_stopping_processes_another_session_owns_is_blocked
      with_worktree do |root, home|
        service_owners(home, root, "one", "two")

        assert_equal(
          [
            2,
            "BLOCKED: another session owns services in #{File.realpath(root)}.\n"
          ],
          call(
            "devenv processes stop",
            cwd: root,
            home: home,
            session_id: "one"
          )
        )
      end
    end

    def test_env_cannot_stop_another_worktrees_owned_services
      with_worktree do |root, home|
        service_owners(home, root, "two")

        assert_equal(
          [
            2,
            "BLOCKED: another session owns services in #{File.realpath(root)}.\n"
          ],
          call(
            "env -C #{root} devenv down",
            cwd: home,
            home: home,
            session_id: "one"
          )
        )
      end
    end

    def test_the_only_owner_can_stop_one_process
      with_worktree do |root, home|
        service_owners(home, root, "one")

        assert_equal [0, ""],
                     call(
                       "devenv processes stop web",
                       cwd: root,
                       home: home,
                       session_id: "one"
                     )
      end
    end

    def test_worktree_devenv_starts_detached
      with_worktree do |root, home|
        assert_equal [2, DEVENV_DETACH_MESSAGE],
                     call("devenv up", cwd: root, home: home)
      end
    end

    def test_worktree_processes_start_detached
      with_worktree do |root, home|
        assert_equal [2, DEVENV_DETACH_MESSAGE],
                     call("devenv processes up", cwd: root, home: home)
      end
    end

    def test_worktree_devenv_can_detach_with_the_long_option
      with_worktree do |root, home|
        assert_equal [0, ""], call("devenv up --detach", cwd: root, home: home)
      end
    end

    def test_processes_started_and_stopped_count_as_devenv_services
      with_session_worktree do |root, home, session|
        start = -> do
          call("devenv up -d", cwd: root, home: home, session_id: session)
        end

        ran(home, session, root, "devenv processes up -d")
        assert_equal [2, DEVENV_RUNNING_MESSAGE], start.call

        ran(home, session, root, "devenv processes down")
        assert_equal [0, ""], start.call
      end
    end

    def test_worktree_devenv_starts_from_the_root
      with_worktree do |root, home|
        nested = "#{root}/app"
        FileUtils.mkdir_p(nested)

        assert_equal [2, DEVENV_ROOT_MESSAGE],
                     call("devenv up -d", cwd: nested, home: home)
      end
    end

    def test_detached_worktree_devenv_from_the_root_is_allowed
      with_worktree do |root, home|
        assert_equal [0, ""], call("devenv up -d", cwd: root, home: home)
      end
    end

    def test_symlinked_worktree_root_is_allowed
      Dir.mktmpdir do |home|
        actual = "#{home}/actual"
        root = "#{home}/Code/worktrees/project/task"
        FileUtils.mkdir_p(File.dirname(root))
        system(
          "git",
          "init",
          "--quiet",
          "--initial-branch=feature",
          actual,
          out: File::NULL,
          err: File::NULL
        ) or raise "git init failed"
        File.symlink(actual, root)

        assert_equal [0, ""], call("devenv up -d", cwd: root, home: home)
      end
    end

    def test_second_devenv_start_in_a_session_worktree_is_blocked
      with_session_worktree do |root, home, session|
        ran(home, session, root, "devenv up -d >/dev/null 2>&1")

        assert_equal [2, DEVENV_RUNNING_MESSAGE],
                     call(
                       "devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_starting_another_worktree_keeps_the_first_started
      with_session_worktree do |root, home, session|
        other = "#{home}/Code/worktrees/backend/other"
        git("init", "--quiet", "--initial-branch=other", other)
        ran(home, session, root, "devenv up -d")
        ran(home, session, other, "devenv up -d")

        assert_equal [2, DEVENV_RUNNING_MESSAGE],
                     call(
                       "devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    {
      "pi_which_reports_the_directory_before_cd" => "feature",
      "claude_code_which_reports_the_directory_after_cd" => "other"
    }.each do |host, reported|
      define_method("test_a_start_after_cd_counts_there_in_#{host}") do
        with_session_worktree do |root, home, session|
          other = "#{home}/Code/worktrees/backend/other"
          git("init", "--quiet", "--initial-branch=other", other)
          ran(
            home,
            session,
            "#{home}/Code/worktrees/backend/#{reported}",
            "cd ../other && devenv up -d"
          )
          start = ->(cwd) do
            call("devenv up -d", cwd: cwd, home: home, session_id: session)
          end

          assert_equal [2, DEVENV_RUNNING_MESSAGE], start.call(other)
          assert_equal [0, ""], start.call(root)
        end
      end
    end

    def test_a_start_after_a_cd_already_reported_as_entered_counts_there
      with_session_worktree do |root, home, session|
        ran(home, session, root, "cd feature && devenv up -d")

        assert_equal [2, DEVENV_RUNNING_MESSAGE],
                     call(
                       "devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_a_start_after_a_cd_from_home_counts_there
      with_session_worktree do |root, home, session|
        other = "#{home}/Code/worktrees/backend/other"
        git("init", "--quiet", "--initial-branch=other", other)
        ran(
          home,
          session,
          root,
          "cd ~/Code/worktrees/backend/other && devenv up -d"
        )

        assert_equal [2, DEVENV_RUNNING_MESSAGE],
                     call(
                       "devenv up -d",
                       cwd: other,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_devenv_start_in_a_missing_directory_is_blocked
      with_session_worktree do |root, home, session|
        assert_equal [2, DEVENV_ROOT_MESSAGE],
                     call(
                       "cd missing && devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_devenv_start_after_devenv_down_is_allowed
      with_session_worktree do |root, home, session|
        ran(home, session, root, "devenv up -d")
        ran(home, session, root, "devenv down")

        assert_equal [0, ""],
                     call(
                       "devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_restart_in_one_command_is_allowed
      with_session_worktree do |root, home, session|
        ran(home, session, root, "devenv up -d")

        assert_equal [0, ""],
                     call(
                       "devenv down && devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_a_process_stop_leaves_the_worktree_started
      with_session_worktree do |root, home, session|
        ran(home, session, root, "devenv up -d")

        assert_equal [2, DEVENV_RUNNING_MESSAGE],
                     call(
                       "devenv processes stop web && devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_a_shared_worktree_can_start_crashed_services_again
      with_session_worktree do |root, home, session|
        ran(home, session, root, "devenv up -d")
        service_owners(home, root, session, "two")

        assert_equal [0, ""],
                     call(
                       "devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_another_session_starts_its_own_devenv
      with_session_worktree do |root, home, session|
        ran(home, session, root, "devenv up -d")

        assert_equal [0, ""],
                     call(
                       "devenv up -d",
                       cwd: root,
                       home: home,
                       session_id: "other"
                     )
      end
    end

    def test_devenv_start_in_another_worktree_is_allowed
      with_session_worktree do |root, home, session|
        other = "#{home}/Code/worktrees/backend/other"
        git("init", "--quiet", "--initial-branch=other", other)
        ran(home, session, root, "devenv up -d")

        assert_equal [0, ""],
                     call(
                       "devenv up -d",
                       cwd: other,
                       home: home,
                       session_id: session
                     )
      end
    end

    def test_devenv_outside_a_worktree_is_allowed
      assert_equal [0, ""], call("devenv up")
    end

    def test_devenv_options_do_not_hide_an_attached_start
      with_worktree do |root, home|
        assert_equal [2, DEVENV_DETACH_MESSAGE],
                     call("devenv -q up", cwd: root, home: home)
      end
    end

    def test_devenv_after_another_command_is_guarded
      with_worktree do |root, home|
        assert_equal [2, DEVENV_DETACH_MESSAGE],
                     call("printf ready && devenv up", cwd: root, home: home)
      end
    end

    def test_other_devenv_subcommand_in_a_worktree_is_allowed
      with_worktree do |root, home|
        assert_equal [0, ""], call("devenv shell", cwd: root, home: home)
      end
    end

    def test_other_devenv_subcommand_does_not_hide_later_startup
      with_worktree do |root, home|
        assert_equal [2, DEVENV_DETACH_MESSAGE],
                     call("devenv shell && devenv up", cwd: root, home: home)
      end
    end

    def test_detached_devenv_in_a_non_repository_worktree_path_is_blocked
      Dir.mktmpdir do |home|
        root = "#{home}/Code/worktrees/project/task"
        FileUtils.mkdir_p(root)

        assert_equal [2, DEVENV_ROOT_MESSAGE],
                     call("devenv up -d", cwd: root, home: home)
      end
    end

    def test_unrelated_up_command_in_a_worktree_is_allowed
      with_worktree do |root, home|
        assert_equal [0, ""], call("tool up", cwd: root, home: home)
      end
    end

    def test_uv_run_in_the_main_checkout_uses_a_worktree
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("uv run pytest", cwd: root, home: home)
      end
    end

    def test_uv_run_outside_a_python_project_is_allowed
      with_repository("project", branch: "main") do |root, home|
        assert_equal [0, ""], call("uv run pytest", cwd: root, home: home)
      end
    end

    def test_earlier_command_does_not_hide_main_checkout_uv_run
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call(
                       "printf ready && uv run pytest",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_read_only_uv_run_in_the_main_checkout_preserves_the_environment
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call(
                       "uv run --no-sync --locked pytest",
                       cwd: root,
                       home: home
                     )
      end
    end

    {
      "long" => "uv run --help",
      "short" => "uv run -h"
    }.each do |form, command|
      define_method(
        "test_uv_run_help_by_the_#{form}_option_in_the_main_checkout_is_allowed"
      ) do
        with_python_main_checkout do |root, home|
          assert_equal [0, ""], call(command, cwd: root, home: home)
        end
      end
    end

    def test_help_of_a_command_run_by_uv_in_the_main_checkout_is_guarded
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("uv run pytest --help", cwd: root, home: home)
      end
    end

    def test_no_sync_alone_does_not_protect_the_lockfile
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("uv run --no-sync pytest", cwd: root, home: home)
      end
    end

    def test_locked_alone_does_not_protect_the_environment
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("uv run --locked pytest", cwd: root, home: home)
      end
    end

    def test_wrapped_uv_run_in_the_main_checkout_uses_a_worktree
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call(
                       "devenv shell -- uv run pytest",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_wrapped_read_only_uv_run_preserves_the_main_checkout
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call(
                       "devenv shell -- uv run --locked --no-sync pytest",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_other_devenv_wrapper_in_the_main_checkout_is_guarded
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("devenv exec -- uv run pytest", cwd: root, home: home)
      end
    end

    def test_short_wrapped_uv_run_in_the_main_checkout_is_guarded
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("devenv shell -- uv run", cwd: root, home: home)
      end
    end

    def test_wrapped_uv_path_in_the_main_checkout_is_guarded
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call(
                       "devenv shell -- /usr/bin/uv run pytest",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_devenv_without_uv_run_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call("devenv shell -- pytest", cwd: root, home: home)
      end
    end

    def test_wrapped_non_run_uv_command_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call("devenv shell -- uv lock", cwd: root, home: home)
      end
    end

    def test_wrapped_unrelated_run_command_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call("devenv shell -- tool run", cwd: root, home: home)
      end
    end

    def test_non_run_uv_command_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""], call("uv lock --check", cwd: root, home: home)
      end
    end

    def test_unrelated_run_command_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""], call("tool run pytest", cwd: root, home: home)
      end
    end

    def test_unrelated_shell_wrapper_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call("tool shell -- uv run pytest", cwd: root, home: home)
      end
    end

    def test_uv_path_in_the_main_checkout_is_guarded
      with_python_main_checkout do |root, home|
        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call("/usr/bin/uv run pytest", cwd: root, home: home)
      end
    end

    def test_environment_assignment_in_the_main_checkout_is_allowed
      with_python_main_checkout do |root, home|
        assert_equal [0, ""], call("FOO=bar", cwd: root, home: home)
      end
    end

    def test_wrapped_uv_in_another_worktree_is_allowed_from_a_main_checkout
      from_python_main_checkout_to_worktree do |main, home, job|
        assert_equal [0, ""],
                     call(
                       "cd #{job} && devenv shell -- uv run pytest",
                       cwd: main,
                       home: home
                     )
      end
    end

    def test_bare_python_tool_in_another_worktree_is_blocked_from_a_main_checkout
      from_python_main_checkout_to_worktree do |main, home, job|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("cd #{job} && pytest", cwd: main, home: home)
      end
    end

    def test_attached_devenv_in_another_worktree_is_blocked_from_a_main_checkout
      from_python_main_checkout_to_worktree do |main, home, job|
        assert_equal [2, DEVENV_DETACH_MESSAGE],
                     call("cd #{job} && devenv up", cwd: main, home: home)
      end
    end

    def test_uv_run_in_another_main_checkout_is_blocked_from_a_worktree
      with_python_main_checkout do |main, home|
        worktree = "#{home}/Code/worktrees/backend/feature"
        git("init", "--quiet", "--initial-branch=feature", worktree)

        assert_equal [2, MAIN_CHECKOUT_UV_MESSAGE],
                     call(
                       "cd #{main} && uv run pytest",
                       cwd: worktree,
                       home: home
                     )
      end
    end

    def test_missing_home_does_not_make_a_python_project_a_managed_checkout
      with_python_main_checkout do |root, home|
        assert_equal [0, ""],
                     call("uv run pytest", cwd: root, home: "#{home}/missing")
      end
    end

    def test_repository_outside_code_is_not_guarded
      Dir.mktmpdir do |home|
        root = "#{home}/project"
        git("init", "--quiet", "--initial-branch=main", root)
        File.write("#{root}/pyproject.toml", "[project]\nname = 'example'\n")

        assert_equal [0, ""], call("uv run pytest", cwd: root, home: home)
      end
    end

    def test_linked_checkout_outside_the_worktree_directory_is_not_guarded
      with_repositories do |main, home|
        linked = "#{home}/Code/linked"
        git("-C", main, "worktree", "add", "--quiet", "-b", "feature", linked)
        File.write("#{linked}/pyproject.toml", "[project]\nname = 'example'\n")

        assert_equal [0, ""], call("uv run pytest", cwd: linked, home: home)
      end
    end

    def test_bare_uv_is_blocked_in_a_python_worktree
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("uv run pytest", cwd: root, home: home)
      end
    end

    def test_bare_python_tool_is_blocked_in_a_python_worktree
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("pytest", cwd: root, home: home)
      end
    end

    def test_environment_prefix_does_not_hide_a_python_tool
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("env FOO=bar python -m pytest", cwd: root, home: home)
      end
    end

    def test_python_tool_path_is_blocked
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("/usr/bin/pytest", cwd: root, home: home)
      end
    end

    def test_python_tool_run_through_command_is_blocked
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("command pytest", cwd: root, home: home)
      end
    end

    def test_python3_is_blocked
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("python3 script.py", cwd: root, home: home)
      end
    end

    def test_environment_assignment_is_allowed
      with_python_worktree do |root, home|
        assert_equal [0, ""], call("FOO=bar", cwd: root, home: home)
      end
    end

    def test_earlier_command_does_not_hide_a_python_tool
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("printf ready && ruff check", cwd: root, home: home)
      end
    end

    def test_wrapped_python_tool_is_allowed
      with_python_worktree do |root, home|
        assert_equal [0, ""],
                     call(
                       "devenv shell -- uv run pytest",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_python_tools_in_a_shell_inside_devenv_are_allowed
      with_python_worktree do |root, home|
        assert_equal [0, ""],
                     call(
                       "devenv shell -- bash -c 'ruff check . && pytest -q' 2>&1 | tail -3",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_python_tools_in_a_nested_shell_inside_devenv_are_allowed
      with_python_worktree do |root, home|
        assert_equal [0, ""],
                     call(
                       %q(devenv shell -- sh -c "bash -c 'pytest -q'"),
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_python_tool_in_a_shell_outside_devenv_is_blocked
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("bash -c 'pytest -q'", cwd: root, home: home)
      end
    end

    def test_python_tool_after_a_devenv_shell_is_blocked
      with_python_worktree do |root, home|
        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call(
                       "devenv shell -- sh -c 'ruff check'; pytest -q",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_uv_tool_environment_is_allowed
      with_python_worktree do |root, home|
        assert_equal [0, ""],
                     call("uv tool run ruff check", cwd: root, home: home)
      end
    end

    def test_uvx_is_allowed
      with_python_worktree do |root, home|
        assert_equal [0, ""], call("uvx ruff check", cwd: root, home: home)
      end
    end

    def test_global_python_is_allowed_outside_a_python_project
      with_worktree do |root, home|
        File.write("#{root}/devenv.nix", "{ }\n")

        assert_equal [0, ""], call("python script.py", cwd: root, home: home)
      end
    end

    def test_python_project_without_devenv_is_not_guarded
      with_worktree do |root, home|
        File.write("#{root}/pyproject.toml", "[project]\nname = 'example'\n")

        assert_equal [0, ""], call("python script.py", cwd: root, home: home)
      end
    end

    def test_nested_global_python_is_allowed_outside_a_python_project
      with_worktree do |root, home|
        nested = "#{root}/scripts/tools"
        FileUtils.mkdir_p(nested)
        File.write("#{root}/devenv.nix", "{ }\n")

        assert_equal [0, ""], call("python task.py", cwd: nested, home: home)
      end
    end

    def test_global_python_is_allowed_from_a_symlinked_worktree
      Dir.mktmpdir do |home|
        actual = "#{home}/actual"
        root = "#{home}/Code/worktrees/project/task"
        FileUtils.mkdir_p(File.dirname(root))
        system(
          "git",
          "init",
          "--quiet",
          "--initial-branch=feature",
          actual,
          out: File::NULL,
          err: File::NULL
        ) or raise "git init failed"
        File.write("#{actual}/devenv.nix", "{ }\n")
        File.symlink(actual, root)

        assert_equal [0, ""], call("python task.py", cwd: root, home: home)
      end
    end

    def test_nested_python_project_is_guarded
      with_python_worktree do |root, home|
        nested = "#{root}/packages/app"
        FileUtils.mkdir_p(nested)
        FileUtils.mv(
          "#{root}/pyproject.toml",
          "#{root}/packages/pyproject.toml"
        )

        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("pyright", cwd: nested, home: home)
      end
    end

    def test_uv_lock_identifies_a_python_project
      with_worktree do |root, home|
        File.write("#{root}/devenv.nix", "{ }\n")
        File.write("#{root}/uv.lock", "version = 1\n")

        assert_equal [2, PYTHON_DEVENV_MESSAGE],
                     call("mutmut run", cwd: root, home: home)
      end
    end

    private

    def with_session_worktree
      with_worktree { |root, home| yield root, home, "session" }
    end

    def ran(home, session, cwd, command)
      Guard.run(
        {
          "hook_event_name" => "PostToolUse",
          "session_id" => session,
          "tool_name" => "Bash",
          "tool_input" => {
            "command" => command
          },
          "cwd" => cwd
        },
        home
      )
    end

    def service_owners(home, root, *sessions)
      directory = "#{home}/.local/state/agent-worktree"
      FileUtils.mkdir_p(directory)
      lease = { owners: sessions.to_h { |session| [session, 1] } }
      roots = { File.realpath(root) => lease }
      File.write("#{directory}/state.json", JSON.generate(roots: roots))
    end

    def with_python_main_checkout
      with_repository("project", branch: "main") do |root, home|
        File.write("#{root}/pyproject.toml", "[project]\nname = 'example'\n")
        yield root, home
      end
    end

    def from_python_main_checkout_to_worktree
      with_python_main_checkout do |main, home|
        job = "#{home}/Code/worktrees/renovate/job"
        git("init", "--quiet", "--initial-branch=job", job)
        File.write("#{job}/devenv.nix", "{ }\n")
        File.write("#{job}/pyproject.toml", "[project]\nname = 'example'\n")
        yield main, home, job
      end
    end

    def with_python_worktree
      with_worktree do |root, home|
        File.write("#{root}/devenv.nix", "{ }\n")
        File.write("#{root}/pyproject.toml", "[project]\nname = 'example'\n")
        yield root, home
      end
    end
  end
end
