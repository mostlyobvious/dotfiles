require_relative "../support/guard_helpers"

module AgentHooks
  class GitPushPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::Git.call"
    cover "AgentHooks::Guard::Policies::Git.push_decision"
    cover "AgentHooks::Guard::Policies::Git.protected_branch"
    cover "AgentHooks::Guard::Policies::Git.chattermill_main?"
    cover "AgentHooks::Guard::GitRepository.branch"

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

    def test_push_to_master_ref_is_blocked
      command = "git push origin HEAD:refs/heads/master"

      assert_equal needs_go(command, "pushes a protected branch."),
                   call(command)
    end
  end
end
