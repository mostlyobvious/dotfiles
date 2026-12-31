require "fileutils"

module AgentHooks
  module Worktree
    module Creator
      def self.call(event, env, out, err)
        home = env.fetch("HOME")
        name = event.fetch("name")
        cwd = event.fetch("cwd")
        pi = event.key?("host")
        retry_instruction =
          if pi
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
        common_dir =
          capture(
            [
              "git",
              "-C",
              checkout,
              "rev-parse",
              "--path-format=absolute",
              "--git-common-dir"
            ],
            env
          )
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
          existing_common_dir =
            capture(
              [
                "git",
                "-C",
                destination,
                "rev-parse",
                "--path-format=absolute",
                "--git-common-dir"
              ],
              env
            )
          if existing_common_dir&.chomp == common_dir.chomp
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

        origin_head =
          capture(
            [
              "git",
              "-C",
              main_root,
              "symbolic-ref",
              "--quiet",
              "refs/remotes/origin/HEAD"
            ],
            env
          )
        unless origin_head
          execute(
            ["git", "-C", main_root, "remote", "set-head", "origin", "--auto"],
            env,
            err
          )
          origin_head =
            capture(
              [
                "git",
                "-C",
                main_root,
                "symbolic-ref",
                "--quiet",
                "refs/remotes/origin/HEAD"
              ],
              env
            )
        end
        base_ref = "HEAD"
        if origin_head
          origin_ref = origin_head.chomp
          base_ref = origin_ref.delete_prefix("refs/remotes/")
          local_branch = base_ref.delete_prefix("origin/")
          local_contains_origin =
            capture(
              [
                "git",
                "-C",
                main_root,
                "merge-base",
                "--is-ancestor",
                origin_ref,
                "refs/heads/#{local_branch}"
              ],
              env
            )
          base_ref = local_branch if local_contains_origin
        end

        FileUtils.mkdir_p(File.dirname(destination))
        branch_exists =
          !capture(
            [
              "git",
              "-C",
              main_root,
              "show-ref",
              "--verify",
              "--quiet",
              "refs/heads/#{name}"
            ],
            env
          ).nil?
        remote_exists =
          !capture(
            [
              "git",
              "-C",
              main_root,
              "show-ref",
              "--verify",
              "--quiet",
              "refs/remotes/origin/#{name}"
            ],
            env
          ).nil?
        command = ["git", "-C", main_root, "worktree", "add"]
        command +=
          if branch_exists
            [destination, name]
          elsif remote_exists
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

      def self.capture(command, env)
        result = CommandRunner.run(command, env)
        result.output if result.success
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

      private_class_method :capture, :execute, :fail_with
    end
    private_constant :Creator
  end
end
