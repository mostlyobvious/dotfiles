require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "support/guard_runner"

class AgentGuardCodexTest < Minitest::Test
  include GuardRunner

  def test_direct_creation_points_codex_to_the_managed_worktree_command
    result =
      run_guard("git worktree add ../feature", codex: true, tool_name: "Bash")
    assert_equal 2, result[:status]
    assert_includes result[:stderr], "agent-worktree create <name>"
  end

  def test_reading_commit_loads_change_writing_from_the_codex_skill_directory
    Dir.mktmpdir do |home|
      skills = "#{home}/.agents/skills"
      FileUtils.mkdir_p("#{skills}/change-writing")
      File.write("#{skills}/change-writing/SKILL.md", "Use plain language.")
      result =
        run_guard(
          "cat ~/.agents/skills/commit/SKILL.md",
          codex: true,
          home: home,
          tool_name: "Bash",
          session_id: "one",
          hook_event_name: "PostToolUse",
          tool_response:
            "---\nname: commit\ndescription: Create a commit\n---\n"
        )
      assert_equal 0, result[:status], result[:stderr]
      assert_includes result[:stdout], "Use plain language."
      File.write("#{home}/message", "Fix search\n")
      commit =
        run_guard(
          "git commit -F #{home}/message",
          codex: true,
          home: home,
          tool_name: "Bash",
          session_id: "one"
        )
      assert_equal 0, commit[:status], commit[:stderr]
    end
  end

  def test_a_failed_push_does_not_trigger_the_mr_reminder
    result =
      run_guard(
        "git push origin feature && echo agent-ok",
        codex: true,
        tool_name: "Bash",
        hook_event_name: "PostToolUse",
        tool_response: "rejected: missing agent-ok\n"
      )
    assert_equal 0, result[:status]
    assert_empty result[:stdout]
  end

  def test_a_patch_reminds_the_author_about_each_description
    patch = <<~PATCH
      *** Begin Patch
      *** Update File: README.md
      @@
      +New text
      *** Add File: first-description.md
      +New
      *** Update File: draft.md
      *** Move to: second-description.md
      @@
      +Revised
      *** End Patch
    PATCH
    result =
      run_guard(
        patch,
        codex: true,
        tool_name: "apply_patch",
        hook_event_name: "PostToolUse",
        tool_response:
          "Success. Updated the following files:\nM README.md\nA first-description.md\nM second-description.md\n"
      )
    assert_equal 0, result[:status], result[:stderr]
    assert_includes result[:stdout], "/tmp/repository/first-description.md"
    assert_includes result[:stdout], "/tmp/repository/second-description.md"
  end

  def test_a_failed_patch_does_not_prompt_for_a_description_review
    result =
      run_guard(
        "*** Begin Patch\n*** Update File: description.md\n*** End Patch",
        codex: true,
        tool_name: "apply_patch",
        hook_event_name: "PostToolUse",
        tool_response: "Failed to find expected lines in description.md"
      )
    assert_equal 0, result[:status]
    assert_empty result[:stdout]
  end

  def test_a_missing_skill_names_the_standalone_read_the_guard_observes
    result =
      run_guard("git commit -F /tmp/message", codex: true, tool_name: "Bash")
    assert_equal 2, result[:status]
    assert_includes result[:stderr],
                    "cat ~/.agents/skills/change-writing/SKILL.md"
  end

  def test_shell_edits_point_to_the_codex_editor
    result =
      run_guard("sed -i s/a/b/ README.md", codex: true, tool_name: "Bash")
    assert_equal 2, result[:status]
    assert_includes result[:stderr], "apply_patch"
  end
end
