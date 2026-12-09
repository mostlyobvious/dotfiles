require "open3"

module AgentHooks
  module Guard
    module GitRepository
      Repository = Struct.new(:root, :branch, keyword_init: true)

      def self.current(cwd)
        root = capture(cwd, %w[rev-parse --show-toplevel])
        branch = capture(cwd, %w[branch --show-current])
        Repository.new(root: root.chomp, branch: branch.chomp)
      end

      def self.main_root(path)
        common_dir =
          capture(path, %w[rev-parse --path-format=absolute --git-common-dir])
        File.dirname(common_dir)
      end

      def self.tracked_changes?(cwd)
        output, _, status =
          Open3.capture3(
            "git",
            "-C",
            cwd,
            "status",
            "--porcelain",
            "--untracked-files=no"
          )
        !status.success? || !output.empty?
      end

      def self.capture(cwd, arguments)
        output, = Open3.capture3("git", "-C", cwd, *arguments)
        output
      end

      private_class_method :capture
      private_constant :Repository
    end
    private_constant :GitRepository
  end
end
