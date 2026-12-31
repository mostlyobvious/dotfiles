require "fileutils"
require "tmpdir"

module Repositories
  def with_repository(name, branch:)
    Dir.mktmpdir do |home|
      root = "#{home}/Code/#{name}"
      FileUtils.mkdir_p(File.dirname(root))
      FileUtils.cp_r("#{FIXTURES}/#{branch}", root)
      yield root, home
    end
  end

  def with_worktree(&)
    with_repository("worktrees/backend/feature", branch: "feature", &)
  end

  def with_repositories
    Dir.mktmpdir do |home|
      FileUtils.cp_r(PLAIN, "#{home}/Code")
      yield "#{home}/Code/backend", home
    end
  end

  def with_backend_worktree
    Dir.mktmpdir do |home|
      FileUtils.cp_r(LINKED, "#{home}/Code")
      yield "#{home}/Code/worktrees/backend/feature", home
    end
  end

  def git(*arguments)
    system("git", *arguments, out: File::NULL, err: File::NULL) or
      raise "git #{arguments.join(" ")} failed"
  end

  extend self
  FIXTURES = Dir.mktmpdir("guard-repositories")
  Minitest.after_run { FileUtils.rm_rf(FIXTURES) }
  %w[main master feature].each do |branch|
    git(
      "init",
      "--quiet",
      "--template=",
      "--initial-branch=#{branch}",
      "#{FIXTURES}/#{branch}"
    )
  end

  PLAIN = "#{FIXTURES}/plain"
  Dir.mkdir(PLAIN)
  backend = "#{PLAIN}/backend"
  FileUtils.cp_r("#{FIXTURES}/main", backend)
  File.write("#{backend}/tracked", "original\n")
  git("-C", backend, "add", "tracked")
  git(
    "-C",
    backend,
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

  FileUtils.cp_r(backend, "#{PLAIN}/renovate")

  LINKED = "#{FIXTURES}/linked"
  FileUtils.cp_r(PLAIN, LINKED)
  git(
    "-C",
    "#{LINKED}/backend",
    "worktree",
    "add",
    "--relative-paths",
    "--quiet",
    "-b",
    "feature",
    "#{LINKED}/worktrees/backend/feature"
  )
end
