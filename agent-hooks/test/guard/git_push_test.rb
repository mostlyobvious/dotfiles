require_relative "../support/guard_helpers"

module AgentHooks
  class GitPushPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Git.call"
    cover "AgentHooks::Guard::Policies::Git.push_decision"
    cover "AgentHooks::Guard::Policies::Git.push_positionals"
    cover "AgentHooks::Guard::Policies::Git.protected_branch"
    cover "AgentHooks::Guard::Policies::Git.chattermill_main?"
    cover "AgentHooks::Guard::GitRepository.branch"
    cover "AgentHooks::ShellCommand*"

    def test_plain_force_push_is_blocked
      command = "git push --force origin feature"

      assert_equal policy_blocked(
                     command,
                     "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
                   ),
                   call(command)
    end

    def test_force_push_after_an_unspaced_pipe_is_blocked
      command = "printf ready|git push --force origin feature"

      assert_equal policy_blocked(
                     command,
                     "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
                   ),
                   call(command)
    end

    def test_environment_prefixed_force_push_is_blocked
      command = "env GIT_TRACE=1 git push --force origin feature"

      assert_equal policy_blocked(
                     command,
                     "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
                   ),
                   call(command)
    end

    def test_force_push_with_a_quoted_repository_path_is_blocked
      command = "git -C '/tmp/repository path' push --force origin feature"

      assert_equal policy_blocked(
                     command,
                     "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
                   ),
                   call(command)
    end

    def test_force_push_after_other_git_options_is_blocked
      command = "git --no-pager -c a.b=c push --force origin feature"

      assert_equal policy_blocked(command, FORCE_PUSH_REASON), call(command)
    end

    def test_short_force_push_is_blocked
      command = "git push -f origin feature"

      assert_equal policy_blocked(
                     command,
                     "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
                   ),
                   call(command)
    end

    def test_combined_short_force_push_is_blocked
      command = "git push -vf origin feature"

      assert_equal policy_blocked(
                     command,
                     "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
                   ),
                   call(command)
    end

    def test_plus_refspec_is_a_force_push
      command = "git push origin +feature"

      assert_equal policy_blocked(command, FORCE_PUSH_REASON), call(command)
    end

    def test_plus_refspec_to_main_is_a_force_push
      command = "git push origin +HEAD:main"

      assert_equal policy_blocked(command, FORCE_PUSH_REASON), call(command)
    end

    {
      "delete option" => "git push origin --delete feature",
      "delete option naming main" => "git push origin --delete main",
      "short delete option" => "git push -d origin feature",
      "empty source" => "git push origin :feature",
      "mirror" => "git push --mirror origin",
      "prune" => "git push --prune origin"
    }.each do |name, command|
      define_method(
        "test_deleting_a_remote_branch_by_#{name.tr(" ", "_")}_needs_go"
      ) do
        assert_equal needs_go(command, "deletes remote branches."),
                     call(command)
      end
    end

    def test_deleting_a_remote_branch_proceeds_after_go
      with_session do |home, session|
        command = "git push origin :feature"
        call(command, home: home, session_id: session)
        prompt(home, session, "go")

        assert_equal [0, ""], call(command, home: home, session_id: session)
      end
    end

    def test_force_push_inside_a_shell_c_string_is_blocked
      command = "bash -c 'git push --force origin feature'"

      assert_equal policy_blocked(command, FORCE_PUSH_REASON), call(command)
    end

    {
      "run directly" => "./push.sh",
      "run by bash with an argument" => "bash push.sh feature",
      "run by sh with an option" => "sh -e ./push.sh"
    }.each do |name, command|
      define_method(
        "test_force_push_inside_a_script_#{name.tr(" ", "_")}_is_blocked"
      ) do
        Dir.mktmpdir do |directory|
          File.write(
            "#{directory}/push.sh",
            "git push --force origin feature\n"
          )

          assert_equal policy_blocked(command, FORCE_PUSH_REASON),
                       call(command, cwd: directory)
        end
      end
    end

    def test_script_that_pushes_main_needs_go
      Dir.mktmpdir do |home|
        File.write("#{home}/release.sh", "git push origin main\n")
        command = "~/release.sh"

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, cwd: "/tmp", home: home)
      end
    end

    def test_force_with_lease_is_allowed
      assert_equal [0, ""], call("git push --force-with-lease origin feature")
    end

    def test_push_to_main_is_blocked
      command = "git push origin HEAD:main"

      assert_equal needs_go(command, "pushes a protected branch."),
                   call(command)
    end

    def test_push_of_local_main_is_blocked
      command = "git push origin main"

      assert_equal needs_go(command, "pushes a protected branch."),
                   call(command)
    end

    def test_branch_ending_in_main_is_allowed
      assert_equal [0, ""], call("git push origin domain")
    end

    def test_feature_push_is_allowed
      assert_equal [0, ""], call("git push origin feature")
    end

    def test_plain_push_outside_a_repository_is_allowed
      Dir.mktmpdir do |directory|
        assert_equal [0, ""], call("git push", cwd: directory)
      end
    end

    def test_plain_push_from_main_is_blocked
      with_repository("backend", branch: "main") do |root, home|
        assert_equal needs_go("git push", "pushes a protected branch."),
                     call("git push", cwd: root, home: home)
      end
    end

    def test_plain_push_from_a_feature_branch_is_allowed
      with_repository("backend", branch: "feature") do |root, home|
        assert_equal [0, ""], call("git push", cwd: root, home: home)
      end
    end

    def test_main_branch_can_push_an_explicit_feature_ref
      with_repository("backend", branch: "main") do |root, home|
        assert_equal [0, ""],
                     call("git push origin feature", cwd: root, home: home)
        assert_equal [0, ""],
                     call(
                       "git push --porcelain origin feature",
                       cwd: root,
                       home: home
                     )
      end
    end

    def test_main_branch_cannot_push_implicitly_to_an_explicit_remote
      with_repository("backend", branch: "main") do |root, home|
        command = "git push origin"
        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, cwd: root, home: home)

        command = "git push --porcelain origin"
        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, cwd: root, home: home)
      end
    end

    def test_chattermill_pushes_main_directly
      with_repository("chattermill", branch: "main") do |root, home|
        assert_equal [0, ""], call("git push", cwd: root, home: home)
        assert_equal [0, ""],
                     call("git push origin main", cwd: root, home: home)
      end
    end

    def test_chattermill_does_not_push_master
      with_repository("chattermill", branch: "master") do |root, home|
        assert_equal needs_go(
                       "git push origin master",
                       "pushes a protected branch."
                     ),
                     call("git push origin master", cwd: root, home: home)
      end
    end

    {
      "HEAD" => "git push origin HEAD",
      "@" => "git push origin @",
      "a push option before the remote" => "git push -o ci.skip origin",
      "a feature ref beside main" => "git push origin feature main"
    }.each do |name, command|
      define_method(
        "test_main_branch_pushing_#{name.tr(" @", "_a")}_needs_go"
      ) do
        with_repository("backend", branch: "main") do |root, home|
          assert_equal needs_go(command, "pushes a protected branch."),
                       call(command, cwd: root, home: home)
        end
      end
    end

    def test_feature_branch_can_push_head
      with_repository("backend", branch: "feature") do |root, home|
        assert_equal [0, ""],
                     call("git push origin HEAD", cwd: root, home: home)
      end
    end

    {
      "every branch" => "git push --all origin",
      "every branch by its newer name" => "git push --branches origin"
    }.each do |name, command|
      define_method(
        "test_feature_branch_pushing_#{name.tr(" ", "_")}_needs_go"
      ) do
        with_repository("backend", branch: "feature") do |root, home|
          assert_equal needs_go(command, "pushes a protected branch."),
                       call(command, cwd: root, home: home)
        end
      end
    end

    def test_feature_branch_pushing_main_after_a_push_option_needs_go
      with_repository("backend", branch: "feature") do |root, home|
        command = "git push -o ci.skip origin main"

        assert_equal needs_go(command, "pushes a protected branch."),
                     call(command, cwd: root, home: home)
      end
    end

    def test_main_branch_can_push_head_to_a_feature_ref
      with_repository("backend", branch: "main") do |root, home|
        assert_equal [0, ""],
                     call("git push origin HEAD:feature", cwd: root, home: home)
      end
    end

    def test_push_into_a_repository_on_main_from_elsewhere_needs_go
      with_repository("backend", branch: "main") do |root, home|
        with_repository("tools", branch: "feature") do |elsewhere, _|
          command = "git -C #{root} push"

          assert_equal needs_go(command, "pushes a protected branch."),
                       call(command, cwd: elsewhere, home: home)
        end
      end
    end

    def test_push_into_a_feature_repository_from_main_is_allowed
      with_repository("backend", branch: "feature") do |root, home|
        with_repository("tools", branch: "main") do |elsewhere, _|
          assert_equal [0, ""],
                       call("git -C #{root} push", cwd: elsewhere, home: home)
        end
      end
    end

    def test_chattermill_named_with_git_c_pushes_main_directly
      with_repository("chattermill", branch: "main") do |root, home|
        with_repository("tools", branch: "feature") do |elsewhere, _|
          assert_equal [0, ""],
                       call(
                         "git -C #{root} push origin main",
                         cwd: elsewhere,
                         home: home
                       )
        end
      end
    end

    def test_chattermill_entered_with_cd_pushes_main_directly
      with_repository("chattermill", branch: "main") do |root, home|
        with_repository("tools", branch: "feature") do |elsewhere, _|
          assert_equal [0, ""],
                       call(
                         "cd #{root} && git push origin main",
                         cwd: elsewhere,
                         home: home
                       )
        end
      end
    end

    def test_main_of_a_repository_entered_from_chattermill_needs_go
      with_repository("chattermill", branch: "main") do |root, home|
        with_repository("tools", branch: "main") do |elsewhere, _|
          command = "cd #{elsewhere} && git push"

          assert_equal needs_go(command, "pushes a protected branch."),
                       call(command, cwd: root, home: home)
        end
      end
    end

    {
      "devenv shell" => "devenv shell -- git push --force origin feature",
      "devenv shell without a separator" =>
        "devenv shell git push --force origin feature",
      "command" => "command git push --force origin feature",
      "exec" => "exec git push --force origin feature",
      "nohup" => "nohup git push --force origin feature",
      "timeout" => "timeout 60 git push --force origin feature",
      "two wrappers" => "nohup command git push --force origin feature",
      "an absolute path" => "/usr/bin/git push --force origin feature"
    }.each do |name, command|
      define_method(
        "test_force_push_through_#{name.tr(" ", "_")}_is_blocked"
      ) do
        assert_equal policy_blocked(command, FORCE_PUSH_REASON), call(command)
      end
    end

    def test_force_push_in_a_script_run_by_another_script_is_blocked
      Dir.mktmpdir do |directory|
        File.write("#{directory}/release.sh", "sh push.sh\n")
        File.write("#{directory}/push.sh", "git push --force origin feature\n")

        assert_equal policy_blocked("sh release.sh", FORCE_PUSH_REASON),
                     call("sh release.sh", cwd: directory)
      end
    end

    def test_command_lookup_is_not_a_git_call
      assert_equal [0, ""], call("command -v git")
    end

    def test_push_to_master_ref_is_blocked
      command = "git push origin HEAD:refs/heads/master"

      assert_equal needs_go(command, "pushes a protected branch."),
                   call(command)
    end
  end
end
