require "open3"

module AgentHooks
  module GitRepository
    Repository = Struct.new(:root, :main_root, keyword_init: true)

    def self.read(cwd, arguments, env = {})
      output, _, status = Open3.capture3(env, "git", "-C", cwd, *arguments)
      output.chomp if status.success?
    end

    def self.current(cwd, env = {})
      output =
        read(
          cwd,
          %w[rev-parse --path-format=absolute --show-toplevel --git-common-dir],
          env
        )
      root, common_dir = output.to_s.lines(chomp: true)
      Repository.new(root: root.to_s, main_root: File.dirname(common_dir.to_s))
    end

    def self.common_dir(cwd, env)
      read(cwd, %w[rev-parse --path-format=absolute --git-common-dir], env)
    end

    def self.root(cwd, env)
      read(cwd, %w[rev-parse --show-toplevel], env)
    end

    def self.origin_head(cwd, env)
      read(cwd, %w[symbolic-ref --quiet refs/remotes/origin/HEAD], env)
    end

    def self.branch(cwd, env = {})
      read(cwd, %w[branch --show-current], env).to_s
    end

    def self.tracked_changes?(cwd)
      read(cwd, %w[status --porcelain --untracked-files=no]) != ""
    end

    private_constant :Repository
  end
end
