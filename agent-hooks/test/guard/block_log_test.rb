require_relative "../support/guard_helpers"

module AgentHooks
  class BlockLogTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard.run"
    cover "AgentHooks::Guard.log_block"
    cover "AgentHooks::Guard.log"
    cover "AgentHooks::Guard::Facts.prompt"
    cover "AgentHooks::Guard::Facts.block"
    cover "AgentHooks::Guard::Policies.evaluate"
    cover "AgentHooks::Guard::Policies.named"
    cover "AgentHooks::Guard::Policies.require_go"
    cover "AgentHooks::Guard::Policies.approval_decision"
    cover "AgentHooks::Guard::Policies::Git.push_decision"
    cover "AgentHooks::Guard::Policies::Git.discard_decision"
    cover "AgentHooks::Guard::Policies::ColdRead.call"

    def test_a_block_records_its_policy_input_and_reason
      with_session do |home, session|
        call(
          "git push --force",
          home: home,
          session_id: session,
          tool_name: "Bash"
        )
        record = blocks(home).first

        assert_in_delta Time.now.to_i, record.delete("at"), 5
        assert_equal(
          {
            "session" => session,
            "harness" => "claude",
            "tool" => "Bash",
            "cwd" => "/tmp/repository",
            "policy" => "git",
            "input" => {
              "command" => "git push --force"
            },
            "message" => "BLOCKED: 'git push --force' #{FORCE_PUSH_REASON}\n"
          },
          record
        )
      end
    end

    def test_a_block_records_the_model_that_ran_the_command
      with_session do |home, session|
        call(
          "git push --force",
          home: home,
          session_id: session,
          model: "claude-opus-5-5"
        )

        assert_equal "claude-opus-5-5", blocks(home).first["model"]
      end
    end

    def test_each_block_appends_a_record
      with_session do |home, session|
        2.times { call("git push --force", home: home, session_id: session) }

        assert_equal %w[git git], blocks(home).map { |record| record["policy"] }
      end
    end

    def test_the_users_next_message_after_a_block_is_recorded_as_its_reply
      with_session do |home, session|
        call("git push --force", home: home, session_id: session)
        prompt(home, session, "that push is fine, it is my fork")
        record = blocks(home).last

        assert_in_delta Time.now.to_i, record.delete("at"), 5
        assert_equal(
          {
            "session" => session,
            "reply" => "that push is fine, it is my fork"
          },
          record
        )
      end
    end

    def test_only_the_first_message_after_a_block_is_recorded
      with_session do |home, session|
        call("git push --force", home: home, session_id: session)
        prompt(home, session, "go")
        prompt(home, session, "now open the MR")

        assert_equal [nil, "go"], blocks(home).map { |record| record["reply"] }
      end
    end

    def test_a_task_notification_is_not_recorded_as_the_reply
      with_session do |home, session|
        call("git push --force", home: home, session_id: session)
        prompt(home, session, "<task-notification>\n<task-id>b7</task-id>")
        prompt(home, session, "use a lease")

        assert_equal [nil, "use a lease"],
                     blocks(home).map { |record| record["reply"] }
      end
    end

    def test_a_message_without_a_block_records_nothing
      with_session do |home, session|
        prompt(home, session, "push the branch")

        refute File.exist?(log(home))
      end
    end

    def test_a_message_after_an_allowed_command_records_nothing
      with_session do |home, session|
        call("git status", home: home, session_id: session)
        prompt(home, session, "push the branch")

        refute File.exist?(log(home))
      end
    end

    def test_an_allowed_command_records_nothing
      with_session do |home, session|
        assert_equal [0, ""],
                     call("git status", home: home, session_id: session)
        refute File.exist?(log(home))
      end
    end

    def test_uninspectable_shell_is_recorded
      assert_equal %w[unsupported-shell], policies_after("git push $(x)")
    end

    def test_uninspectable_script_is_recorded
      Dir.mktmpdir do |directory|
        File.write("#{directory}/push.sh", "git push origin $(x)\n")

        assert_equal %w[unsupported-shell],
                     policies_after("sh #{directory}/push.sh")
      end
    end

    def test_a_git_rule_is_recorded
      assert_equal %w[git], policies_after("git push --force")
    end

    {
      "a_push_to_main" => "git push origin main",
      "a_branch_deletion" => "git push origin --delete feature",
      "a_forced_clean" => "git clean -f"
    }.each do |name, command|
      define_method("test_#{name}_waiting_for_go_is_recorded_as_a_git_rule") do
        assert_equal %w[git], policies_after(command)
      end
    end

    def test_a_publication_waiting_for_go_is_recorded_as_a_cold_read_rule
      assert_equal %w[cold-read],
                   policies_after("gh pr edit 42 --title Ready", skills: true)
    end

    def test_an_in_place_edit_is_recorded
      assert_equal %w[shell-edit], policies_after("sed -i s/a/b/ notes.txt")
    end

    def test_a_production_exec_is_recorded
      assert_equal %w[production-exec],
                   policies_after(
                     "kubectl --context production exec deploy/backend-web -- bin/rails console"
                   )
    end

    def test_a_devenv_rule_is_recorded
      with_worktree do |root, home|
        call("devenv up", cwd: root, home: home, session_id: "session")

        assert_equal %w[devenv], blocks(home).map { |record| record["policy"] }
      end
    end

    def test_a_commit_before_the_change_writing_skill_is_recorded
      assert_equal %w[change-writing], policies_after("git commit -F message")
    end

    def test_inline_merge_request_creation_is_recorded
      assert_equal %w[merge-request],
                   policies_after("glab mr create", skills: true)
    end

    def test_an_inline_commit_message_is_recorded
      assert_equal %w[commit], policies_after("git commit -m Fix", skills: true)
    end

    def test_claude_credit_is_recorded
      assert_equal %w[attribution],
                   policies_after(
                     "git commit --fixup HEAD -m 'Co-authored-by: Claude'"
                   )
    end

    def test_a_linter_alert_is_recorded
      with_linter(reporting: { "draft.md" => [alert(1, "Drop it.")] }) do |lint|
        with_commit_message("Fix the importer\n") do |path|
          assert_equal %w[prose-lint],
                       policies_after(
                         "git commit -F #{path}",
                         skills: true,
                         lint: lint
                       )
        end
      end
    end

    def test_an_unread_description_is_recorded
      Dir.mktmpdir do |directory|
        description = "#{directory}/mr-description.md"
        File.write(description, "The importer stops at the first bad row.\n")

        assert_equal %w[cold-read],
                     policies_after(
                       "mr-describe 42 #{description}",
                       skills: true
                     )
      end
    end

    def test_a_worktree_rule_is_recorded
      assert_equal %w[worktree], policies_after("git worktree add ../feature")
    end

    private

    def policies_after(command, skills: false, **options)
      with_session do |home, session|
        if skills
          change_writing(home, session)
          merge_request(home, session)
        end
        call(command, home: home, session_id: session, **options)
        blocks(home).map { |record| record["policy"] }
      end
    end

    def blocks(home)
      File.readlines(log(home)).map { |line| JSON.parse(line) }
    end

    def log(home)
      "#{home}/.local/state/agent-guard/blocks.jsonl"
    end
  end
end
