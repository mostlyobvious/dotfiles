require "fileutils"
require "tmpdir"

module Repositories
  def with_repositories
    Dir.mktmpdir do |home|
      FileUtils.mkdir_p("#{home}/Code")
      %w[backend renovate].each do |name|
        FileUtils.cp_r(TEMPLATE, "#{home}/Code/#{name}")
      end
      yield "#{home}/Code/backend", home
    end
  end

  def with_backend_worktree
    with_repositories do |backend, home|
      feature = "#{home}/Code/worktrees/backend/feature"
      git("-C", backend, "worktree", "add", "--quiet", "-b", "feature", feature)
      yield feature, home
    end
  end

  def git(*arguments)
    system("git", *arguments, out: File::NULL, err: File::NULL) or
      raise "git #{arguments.join(" ")} failed"
  end

  extend self
  TEMPLATE = Dir.mktmpdir("guard-repository")
  Minitest.after_run { FileUtils.rm_rf(TEMPLATE) }
  git("init", "--quiet", "--template=", "--initial-branch=main", TEMPLATE)
  File.write("#{TEMPLATE}/tracked", "original\n")
  git("-C", TEMPLATE, "add", "tracked")
  git(
    "-C",
    TEMPLATE,
    "-c",
    "user.name=Agent",
    "-c",
    "user.email=agent@example.com",
    "-c",
    "maintenance.auto=false",
    "commit",
    "--quiet",
    "-m",
    "Track file"
  )
end
