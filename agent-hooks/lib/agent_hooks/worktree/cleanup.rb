require "agent_hooks/worktree/merge_request"

module AgentHooks
  module Worktree
    class Cleanup
      Entry =
        Struct.new(
          :name,
          :path,
          :main,
          :branch,
          :tip,
          :dirty,
          :number,
          :state,
          :reason,
          keyword_init: true
        )
      private_constant :Entry

      def initialize(env, out, err)
        @env = env
        @home = env.fetch("HOME")
        @out = out
        @err = err
      end

      def run(names, mode, preview: false)
        @mode = mode
        entries = select_entries(names)
        return 1 unless entries

        plan(entries)
        @out.puts("decision\tworktree\tbranch\ttip\tmr\tstate\tdirty\treason")
        failed = false
        touched = []
        entries.each do |entry|
          decision = entry.reason ? "keep" : "remove"
          if !preview && !entry.reason
            StateFile.update(@env) { |state| decision = remove(entry, state) }
            touched << entry.main if decision == "removed"
          end
          failed = true if decision == "failed" ||
            (mode != :prune && decision == "keep")
          @out.puts(
            [
              decision,
              entry.name,
              entry.branch,
              entry.tip,
              entry.number,
              entry.state,
              entry.dirty,
              entry.reason || entry.state
            ].join("\t")
          )
        end
        if mode == :prune
          touched.uniq.each do |main|
            failed = true unless execute(main, %w[worktree prune])
          end
        end
        failed ? 1 : 0
      end

      private

      def select_entries(names)
        requested = {}
        names.each do |argument|
          path, tip = argument.delete_prefix(Path.base(@home)).split(":", 2)
          if !path || requested.key?(path) || tip == ""
            @err.puts("Invalid or repeated worktree: #{argument}")
            return
          end
          requested[path] = tip
        end
        paths =
          Path
            .directories(@home)
            .to_h { |path| [path.delete_prefix(Path.base(@home)), path] }
        missing = requested.keys - paths.keys
        unless missing.empty?
          @err.puts("Unknown worktree: #{missing.join(", ")}")
          return
        end
        paths = paths.slice(*requested.keys) unless requested.empty?
        paths.map { |name, path| inspect_checkout(name, path, requested[name]) }
      end

      def plan(entries)
        if @mode == :prune
          entries.each_slice(8) do |batch|
            batch.map { |entry| Thread.new { review(entry) } }.each(&:value)
          end
        end
        state = StateFile.read(@env)
        entries.each { |entry| entry.reason ||= protection(entry, state) }
        candidates = entries.reject(&:reason)
        @candidates =
          candidates
            .group_by(&:main)
            .transform_values { |group| group.map(&:branch) }
        candidates.each do |entry|
          entry.reason = "unique commits" unless preserved?(entry)
        end
      end

      def inspect_checkout(name, path, expected)
        entry = Entry.new(name: name, path: path, number: "-", state: "-")
        repo = GitRepository.current(path, @env)
        entry.main = repo.main_root
        unless File.file?("#{path}/.git") && repo.root == path &&
                 path.start_with?(Path.under(@home, entry.main)) &&
                 path != entry.main
          entry.reason = entry.state = "not-a-worktree"
          return entry
        end

        entry.branch = git(path, %w[branch --show-current])
        entry.tip = git(path, %w[rev-parse --verify HEAD])
        entry.dirty = dirty_count(path)
        if !entry.branch || !entry.tip || !entry.dirty
          entry.reason = entry.state = "error"
        elsif expected && expected != entry.tip
          entry.reason = "tip changed"
        elsif entry.branch.empty?
          entry.state = "detached"
          entry.reason = "detached" if @mode == :prune
        end
        entry
      end

      def review(entry)
        return if entry.reason
        entry.number, entry.state =
          MergeRequest.lookup(entry.main, entry.branch, @env)
        entry.reason = entry.state unless %w[merged closed].include?(
          entry.state
        )
      end

      def protection(entry, state)
        if LeaseDecider.owned_by_another?(state, root: entry.path, session: nil)
          return "services owned by another session"
        end
        return "uncommitted changes" if @mode != :force && entry.dirty != 0
        default_reason(entry)
      end

      def default_reason(entry)
        default =
          GitRepository.origin_head(entry.main, @env)&.delete_prefix(
            "refs/remotes/origin/"
          )
        default ||= git(entry.main, %w[symbolic-ref --short HEAD])
        return "unknown default branch" unless default
        "default branch" if default == entry.branch
      end

      def dirty_count(path)
        git(
          path,
          %w[--no-optional-locks status --porcelain --untracked-files=normal]
        )&.lines&.size
      end

      def preserved?(entry)
        return true unless @mode == :prune
        branches =
          git(
            entry.main,
            [
              "for-each-ref",
              "--contains=#{entry.tip}",
              "--format=%(refname:strip=2)",
              "refs/heads"
            ]
          )
        branches &&
          !(branches.lines(chomp: true) - @candidates.fetch(entry.main)).empty?
      end

      def recheck(entry, state)
        current = inspect_checkout(entry.name, entry.path, entry.tip)
        if current.main != entry.main || current.branch != entry.branch
          return "checkout changed"
        end
        current.reason || protection(current, state) ||
          ("unique commits" unless preserved?(entry))
      end

      def remove(entry, state)
        entry.reason = recheck(entry, state)
        return "keep" if entry.reason

        if state.fetch("roots").key?(entry.path) ||
             File.file?("#{entry.path}/devenv.nix")
          unless Devenv.stop(entry.path, @env, @err)
            entry.reason = "service stop failed"
            return "failed"
          end
          LeaseDecider.apply(state, type: :remove_root, root: entry.path)
          entry.reason = recheck(entry, state)
          return "keep" if entry.reason
        end

        command = %w[worktree remove]
        command << "--force" if @mode == :force
        unless execute(entry.main, command + ["--", entry.path])
          entry.reason = "worktree removal failed"
          return "failed"
        end
        remove_branch(entry) unless entry.branch.empty?
        "removed"
      end

      def remove_branch(entry)
        ref = "refs/heads/#{entry.branch}"
        if git(entry.main, ["rev-parse", "--verify", ref]) != entry.tip ||
             default_reason(entry) || !preserved?(entry)
          entry.reason = "branch kept after change"
          return
        end
        flag = @mode == :remove ? "-d" : "-D"
        entry.reason = "branch kept" unless execute(
          entry.main,
          ["branch", flag, "--", entry.branch]
        )
      end

      def git(dir, args)
        GitRepository.read(dir, args, @env)
      end

      def execute(dir, args)
        result = CommandRunner.run(["git", "-C", dir] + args, @env)
        @err.puts(result.output) unless result.success
        result.success
      end
    end
    private_constant :Cleanup
  end
end
