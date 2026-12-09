require "open3"

module AgentHooks
  module Guard
    module GitRepository
      Repository = Struct.new(:root, :main_root, keyword_init: true)

      def self.current(cwd)
        output, =
          Open3.capture3(
            "git",
            "-C",
            cwd,
            "rev-parse",
            "--path-format=absolute",
            "--show-toplevel",
            "--git-common-dir"
          )
        root, common_dir = output.lines(chomp: true)
        Repository.new(
          root: root.to_s,
          main_root: File.dirname(common_dir.to_s)
        )
      end

      def self.branch(cwd)
        output, = Open3.capture3("git", "-C", cwd, "branch", "--show-current")
        output.chomp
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

      private_constant :Repository
    end
    private_constant :GitRepository
  end
end
