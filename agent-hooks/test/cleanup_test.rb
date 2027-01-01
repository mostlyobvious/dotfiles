require "minitest/autorun"
require "mutant/minitest/coverage"
require "agent_hooks/worktree"
require_relative "support/worktree_harness"
require_relative "support/repositories"

class CleanupTest < Minitest::Test
  include WorktreeHarness
  include Repositories
  cover "AgentHooks::Worktree*"

  def setup
    setup_worktree_harness
    FileUtils.cp_r(Repositories::LINKED, "#{@home}/Code")
    @main = "#{@home}/Code/backend"
    @feature = "#{@home}/Code/worktrees/backend/feature"
    @bin = "#{@tmp}/tools"
    Dir.mkdir(@bin)
    File.symlink("#{BIN}/devenv", "#{@bin}/devenv")
    %w[gh glab].each do |name|
      File.symlink("#{__dir__}/support/reviews", "#{@bin}/#{name}")
    end
    git(
      "-C",
      @main,
      "remote",
      "add",
      "origin",
      "git@github.com:team/backend.git"
    )
    @log = "#{@tmp}/reviews.log"
    @extra = {
      "PATH" => "#{@bin}:#{ENV.fetch("PATH")}",
      "REVIEWS_LOG" => @log,
      "ALL_REVIEWS" => '[{"number":42,"state":"MERGED"}]'
    }
  end

  def teardown
    teardown_worktree_harness
  end

  def test_list_offers_the_main_checkout_first_inside_a_worktree_without_querying_reviews
    result = run_cli("list", cwd: @feature)
    assert_equal [@main, @feature], result[:stdout].lines(chomp: true)
    refute File.exist?(@log)
  end

  def test_preview_keeps_the_checkout_branch_services_and_state_intact
    FileUtils.touch("#{@feature}/devenv.nix")
    git("-C", @feature, "add", "devenv.nix")
    commit(@feature)
    git("-C", @main, "merge", "--ff-only", "feature")
    result = run_cli("prune", "--dry-run")
    assert_equal 0, result[:status], result[:stderr]
    assert_includes result[:stdout],
                    "remove\tbackend/feature\tfeature\t#{tip}\t42\tmerged\t0"
    assert File.directory?(@feature)
    assert branch?("feature")
    assert_empty devenv_log
    refute File.exist?("#{@state}/agent-worktree/state.json")
  end

  def test_preview_reports_every_branch_when_reviews_overlap
    branches = %w[feature cart search users docs billing]
    branches
      .drop(1)
      .each do |branch|
        path = "#{@home}/Code/worktrees/backend/#{branch}"
        git("-C", @main, "worktree", "add", "-b", branch, path)
      end

    result = run_cli("prune", "--dry-run")
    assert_equal 0, result[:status], result[:stderr]
    rows = result[:stdout].lines.drop(1).map { |line| line.split("\t") }
    assert_equal branches.sort, rows.map { |row| row[2] }
    assert_equal ["merged"], rows.map { |row| row[5] }.uniq
  end

  def test_open_review_takes_precedence_over_a_merged_review
    @extra["OPEN_REVIEWS"] = '[{"number":43,"state":"OPEN"}]'
    result = run_cli("prune")
    assert_includes result[:stdout], "43\topened"
    assert_equal 1, File.readlines(@log).length
    assert File.directory?(@feature)
  end

  def test_gitlab_encodes_the_project_and_branch_and_retries_a_failed_request
    git(
      "-C",
      @main,
      "remote",
      "set-url",
      "origin",
      "https://gitlab.com/group/api/backend.git"
    )
    git("-C", @feature, "branch", "-m", "fix/search")
    @extra["ALL_REVIEWS"] = '[{"iid":19,"state":"closed"}]'
    @extra["REVIEW_FAILURE"] = "once"
    result = run_cli("prune")
    assert_equal 0, result[:status], result[:stderr]
    assert_includes result[:stdout], "19\tclosed"
    assert_includes File.read(@log),
                    "projects/group%2Fapi%2Fbackend/merge_requests?source_branch=fix%2Fsearch&state=opened"
    refute File.exist?(@feature)
    refute branch?("fix/search")
  end

  def test_two_failed_lookups_keep_the_worktree_and_report_error
    @extra["REVIEW_FAILURE"] = "always"
    result = run_cli("prune")
    assert_equal 2, File.readlines(@log).length
    assert_includes result[:stdout], "\terror\t"
    assert File.directory?(@feature)
  end

  def test_no_review_keeps_the_worktree
    @extra["ALL_REVIEWS"] = "[]"
    assert_includes run_cli("prune")[:stdout], "\tnone\t"
    assert File.directory?(@feature)
  end

  def test_a_malformed_api_response_keeps_the_worktree
    @extra["ALL_REVIEWS"] = "invalid"
    assert_includes run_cli("prune")[:stdout], "\terror\t"
    assert File.directory?(@feature)
  end

  def test_a_detached_head_and_an_unregistered_directory_need_no_review_lookup
    git("-C", @feature, "checkout", "--detach")
    managed_root("notes")
    report = run_cli("prune")[:stdout]
    assert_includes report, "\tdetached\t"
    assert_includes report, "\tnot-a-worktree\t"
    refute File.exist?(@log)
    assert File.directory?(@feature)
  end

  def test_a_repository_without_origin_stays_in_place
    git("-C", @main, "remote", "remove", "origin")
    assert_includes run_cli("prune")[:stdout], "\tunknown-host\t"
    assert File.directory?(@feature)
  end

  def test_untracked_files_keep_a_merged_worktree
    File.write("#{@feature}/notes", "draft")
    assert_includes run_cli("prune")[:stdout], "merged\t1"
    assert File.file?("#{@feature}/notes")
  end

  def test_a_remote_tracking_branch_alone_cannot_preserve_a_local_commit
    commit(@feature)
    git("-C", @main, "update-ref", "refs/remotes/origin/feature", tip)
    assert_includes run_cli("prune")[:stdout], "unique commits"
    assert File.directory?(@feature)
    assert branch?("feature")
  end

  def test_a_failed_branch_lookup_keeps_the_checkout
    File.symlink("#{BIN}/git", "#{@bin}/git")
    @extra["GIT_FAIL_FOR_EACH_REF"] = "1"
    result = run_cli("prune")
    assert_equal 0, result[:status], result[:stderr]
    assert_includes result[:stdout], "keep\tbackend/feature"
    assert File.directory?(@feature)
    assert branch?("feature")
  end

  def test_two_candidates_cannot_preserve_each_others_only_commit
    commit(@feature)
    other = "#{@home}/Code/worktrees/backend/other"
    git("-C", @main, "worktree", "add", "-b", "other", other, "feature")
    result = run_cli("prune")
    assert_equal 2, result[:stdout].scan("unique commits").length
    assert File.directory?(@feature)
    assert File.directory?(other)

    run_cli("prune", "backend/feature:#{tip}")
    refute File.exist?(@feature)
    assert branch?("other")
    assert File.directory?(other)
  end

  def test_a_new_commit_after_preview_keeps_the_worktree_even_if_already_merged
    reviewed = tip
    commit(@feature)
    git("-C", @main, "merge", "--ff-only", "feature")
    result = run_cli("prune", "backend/feature:#{reviewed}")
    assert_includes result[:stdout], "changed"
    assert File.directory?(@feature)
  end

  def test_a_change_during_service_shutdown_keeps_the_checkout
    write_legacy_state("roots" => { @feature => { "owners" => {} } })
    @extra["DEVENV_DOWN_RESULT"] = "edit"
    result = run_cli("prune")
    assert_includes result[:stdout], "uncommitted changes"
    assert File.file?("#{@feature}/notes")
    assert branch?("feature")
  end

  def test_a_locked_worktree_keeps_its_branch_after_removal_fails
    git("-C", @main, "worktree", "lock", @feature)
    result = run_cli("prune")
    assert_equal 1, result[:status]
    assert_includes result[:stdout], "worktree removal failed"
    assert branch?("feature")
  end

  def test_an_active_owner_prevents_even_forced_removal
    write_legacy_state(
      "roots" => {
        @feature => {
          "owners" => {
            "other" => Time.now.to_i
          }
        }
      }
    )
    assert_includes run_cli("prune", "--dry-run")[:stdout],
                    "services owned by a session"
    refute_equal 0, run_cli("remove", "--force", "backend/feature")[:status]
    assert_empty devenv_log
    assert File.directory?(@feature)
    assert branch?("feature")
  end

  def test_a_failed_stop_leaves_the_checkout_for_another_attempt
    write_legacy_state("roots" => { @feature => { "owners" => {} } })
    @extra["DEVENV_DOWN_RESULT"] = "failure"
    result = run_cli("prune")
    assert_equal 1, result[:status]
    assert_includes result[:stderr], "process manager failed"
    assert File.directory?(@feature)
    assert branch?("feature")
    @extra["DEVENV_DOWN_RESULT"] = "missing"
    assert_equal 0, run_cli("prune")[:status]
    refute File.exist?(@feature)
    refute branch?("feature")
    assert_empty JSON.parse(
                   File.read("#{@state}/agent-worktree/state.json")
                 ).fetch("roots")
  end

  def test_force_protects_the_default_branch
    git("-C", @main, "update-ref", "refs/remotes/origin/feature", tip)
    git(
      "-C",
      @main,
      "symbolic-ref",
      "refs/remotes/origin/HEAD",
      "refs/remotes/origin/feature"
    )
    result = run_cli("remove", "--force", "backend/feature")
    assert_includes result[:stdout], "default branch"
    assert File.directory?(@feature)
  end

  def test_remove_keeps_an_unmerged_branch_and_reports_it
    commit(@feature)
    result = run_cli("remove", "backend/feature")
    assert_includes result[:stdout], "branch kept"
    refute File.exist?(@feature)
    assert branch?("feature")
    refute File.exist?(@log)
  end

  def test_only_force_discards_a_dirty_worktree_and_its_unmerged_branch
    commit(@feature)
    File.write("#{@feature}/tracked", "dirty")
    refute_equal 0, run_cli("remove", "backend/feature")[:status]
    assert File.directory?(@feature)
    assert_equal 0, run_cli("remove", "--force", "backend/feature")[:status]
    refute File.exist?(@feature)
    refute branch?("feature")
  end

  def test_a_repeated_selection_cannot_replace_the_reviewed_tip
    result = run_cli("prune", "backend/feature:old", "backend/feature")
    refute_equal 0, result[:status]
    assert File.directory?(@feature)
  end

  def test_force_rejects_paths_outside_the_managed_tree
    refute_equal 0, run_cli("remove", "--force", "../backend")[:status]
    assert File.directory?(@main)
    assert File.directory?(@feature)
  end

  private

  def run_cli(*arguments, cwd: @main)
    if ENV["AGENT_WORKTREE"]
      capture_worktree(
        [ENV.fetch("AGENT_WORKTREE")],
        nil,
        @extra,
        arguments,
        cwd
      )
    else
      run_worktree_source(arguments, @extra, cwd: cwd)
    end
  end

  def tip
    IO.popen(["git", "-C", @feature, "rev-parse", "HEAD"], &:read).chomp
  end

  def branch?(name)
    system(
      "git",
      "-C",
      @main,
      "show-ref",
      "--verify",
      "--quiet",
      "refs/heads/#{name}"
    )
  end

  def commit(path)
    git(
      "-C",
      path,
      "-c",
      "user.name=Agent",
      "-c",
      "user.email=agent@example.com",
      "-c",
      "commit.gpgSign=false",
      "commit",
      "--allow-empty",
      "-m",
      "Local work"
    )
  end
end
