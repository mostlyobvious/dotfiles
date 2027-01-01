module AgentHooks
  module Worktree
    module Path
      def self.base(home)
        "#{home}/Code/worktrees/"
      end

      def self.under(home, main)
        "#{base(home)}#{File.basename(main)}/"
      end

      def self.managed_root(cwd, home)
        prefix = base(home)
        return unless cwd&.start_with?(prefix)

        repo, name = cwd.delete_prefix(prefix).split("/")
        "#{prefix}#{repo}/#{name}" if name
      end

      def self.directories(home)
        children(base(home)).flat_map { |repo| children(repo) }
      end

      def self.children(directory)
        return [] unless File.directory?(directory)
        Dir
          .children(directory)
          .sort
          .filter_map do |name|
            path = File.join(directory, name)
            if !name.match?(/[\r\n\t:]/) && File.directory?(path) &&
                 !File.symlink?(path)
              path
            end
          end
      end

      private_class_method :children

      def self.list(env, out)
        home = env.fetch("HOME")
        common = GitRepository.common_dir(Dir.pwd, env)
        if common
          main = File.dirname(common)
          out.puts(main) if Dir.pwd.start_with?(under(home, main))
        end
        directories(home).each { |path| out.puts(path) }
        0
      end
    end
  end
end
