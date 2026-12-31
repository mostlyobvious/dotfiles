require "fileutils"

module AgentHooks
  module Worktree
    module Creator
      COMMON_DIR = %w[rev-parse --path-format=absolute --git-common-dir].freeze
      ORIGIN_HEAD = %w[symbolic-ref --quiet refs/remotes/origin/HEAD].freeze

      def self.call(event, env, out, err)
        home = env.fetch("HOME")
        name = event.fetch("name")
        cwd = event.fetch("cwd")
        retry_instruction =
          case event["host"]
          when "codex"
            "run agent-worktree create <name> again"
          when "pi"
            "run enter_worktree again"
          else
            "call EnterWorktree with {\"name\":\"#{name}\"} again"
          end
        worktrees = "#{home}/Code/worktrees/"
        checkout =
          if cwd.start_with?(worktrees) && !File.exist?(cwd)
            "#{home}/Code/#{cwd.delete_prefix(worktrees).split("/").first}"
          else
            cwd
          end
        common_dir = git(checkout, COMMON_DIR, env)
        unless common_dir
          return(
            fail_with(
              "Could not find the repository for #{cwd}. Start the session from a repository checkout, then #{retry_instruction}.",
              err
            )
          )
        end

        main_root = File.dirname(common_dir)
        slug = name.gsub(/[^[:alnum:]._-]/, "-")
        destination =
          "#{home}/Code/worktrees/#{File.basename(main_root)}/#{slug}"
        if File.exist?(destination)
          if git(destination, COMMON_DIR, env) == common_dir
            # Sessions also name a worktree by its directory. A rebase leaves no
            # current branch.
            branch =
              if name == slug
                name
              else
                git(destination, %w[branch --show-current], env)
              end
            unless ["", name].include?(branch)
              return(
                fail_with(
                  "Worktree #{destination} holds the branch #{branch}, not #{name}. Choose a different name.",
                  err
                )
              )
            end
            out.puts(destination)
            return 0
          end

          return(
            fail_with(
              "Worktree path exists but is not registered with #{main_root}: #{destination}. Choose a different name.",
              err
            )
          )
        end

        origin_head = git(main_root, ORIGIN_HEAD, env)
        unless origin_head
          execute(
            ["git", "-C", main_root, "remote", "set-head", "origin", "--auto"],
            env,
            err
          )
          origin_head = git(main_root, ORIGIN_HEAD, env)
        end
        base_ref = "HEAD"
        if origin_head
          base_ref = origin_head.delete_prefix("refs/remotes/")
          local_branch = base_ref.delete_prefix("origin/")
          local_contains_origin =
            git(
              main_root,
              [
                "merge-base",
                "--is-ancestor",
                origin_head,
                "refs/heads/#{local_branch}"
              ],
              env
            )
          base_ref = local_branch if local_contains_origin
        end

        FileUtils.mkdir_p(File.dirname(destination))
        command = ["git", "-C", main_root, "worktree", "add"]
        command +=
          if ref?(main_root, "refs/heads/#{name}", env)
            [destination, name]
          elsif ref?(main_root, "refs/remotes/origin/#{name}", env)
            ["--track", "-b", name, destination, "origin/#{name}"]
          else
            ["-b", name, destination, base_ref]
          end
        return 1 unless execute(command, env, err)

        # devenv allow rewrites its whole trust file without a lock, so
        # parallel runs drop each other's entries.
        if File.file?("#{destination}/devenv.nix") &&
             !StateFile.locked(env) {
               execute(%w[devenv allow], env, err, chdir: destination)
             }
          err.puts(
            "devenv allow failed for #{destination}; run it there before using devenv."
          )
        end
        out.puts(destination)
        0
      end

      def self.git(directory, arguments, env)
        result = CommandRunner.run(["git", "-C", directory] + arguments, env)
        result.output.chomp if result.success
      end

      def self.ref?(directory, ref, env)
        !git(directory, ["show-ref", "--verify", "--quiet", ref], env).nil?
      end

      def self.execute(command, env, err, chdir: nil)
        result = CommandRunner.run(command, env, chdir: chdir)
        err.write(result.output)
        result.success
      end

      def self.fail_with(message, err)
        err.puts(message)
        1
      end

      private_class_method :git, :ref?, :execute, :fail_with
      private_constant :COMMON_DIR, :ORIGIN_HEAD
    end
    private_constant :Creator
  end
end
