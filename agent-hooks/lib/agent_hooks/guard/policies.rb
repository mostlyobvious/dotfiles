require_relative "../worktree/lease_decider"
require_relative "../worktree/state_file"

module AgentHooks
  module Guard
    Decision =
      Struct.new(:status, :message, :policy, :output, keyword_init: true)
    Approval = Struct.new(:policy, :reason, :proactive, keyword_init: true)
    Context =
      Struct.new(
        :event,
        :home,
        :command,
        :cwd,
        :program,
        :facts,
        :lint,
        :approvals,
        keyword_init: true
      ) do
        def repository
          @repository ||= GitRepository.current(cwd)
        end

        def host
          event.fetch("host", "claude")
        end
      end

    module Policies
      CLAUDE_WORKTREE_MESSAGE =
        "BLOCKED: call EnterWorktree with {\"name\":\"<worktree name>\"} instead of git worktree add so every command starts in the worktree. For another repository's worktree, run git -C <repository> worktree add ~/Code/worktrees/<repository name>/<name>.\n"
      PI_WORKTREE_MESSAGE =
        "BLOCKED: use the enter_worktree tool instead of git worktree add so the session moves to the worktree. For another repository's worktree, run git -C <repository> worktree add ~/Code/worktrees/<repository name>/<name>.\n"
      CHANGE_WRITING_MESSAGE =
        "BLOCKED: commit messages, MR/PR descriptions, artifacts, and Linear prose require the change-writing skill first: invoke it with the Skill tool (pi: read its SKILL.md). For an MR/PR description, invoke it again after the latest description edit.\n"
      MERGE_REQUEST_SKILL_MESSAGE =
        "BLOCKED: MR/PR descriptions require the merge-request skill first: invoke it with the Skill tool (pi: read its SKILL.md).\n"
      LINEAR_WRITE = /\Amcp__.*linear__(?:save_|submit_diff_review)/i
      LINEAR_PROSE_KEYS = %w[body content description summary title].freeze
      ATTRIBUTION_MESSAGE =
        "BLOCKED: commit messages and MR/PR descriptions must not credit Claude or Anthropic as co-author or generator.\n"
      COMMIT_FILE_MESSAGE =
        "BLOCKED: write commit messages to a file and pass it with git commit -F.\n"
      MR_SCRIPT_MESSAGE =
        "BLOCKED: open GitLab merge requests through a shell script that passes the approved file with --description-file <file>.\n"
      MR_SQUASH_MESSAGE =
        "BLOCKED: GitLab merge request creation requires --squash-before-merge=false.\n"
      DEVENV_DETACH_MESSAGE =
        "BLOCKED: start worktree services with devenv up -d.\n"
      DEVENV_ROOT_MESSAGE =
        "BLOCKED: run devenv up -d from the worktree root.\n"
      DEVENV_RUNNING_MESSAGE =
        "BLOCKED: this session already started devenv services in this worktree, and they run until the session ends. Run the next command without devenv up -d. If a service stopped, run devenv down, then devenv up -d.\n"
      PYTHON_DEVENV_MESSAGE =
        "BLOCKED: run Python project commands through devenv shell -- so they use this worktree's environment.\n"
      MAIN_CHECKOUT_UV_MESSAGE =
        "BLOCKED: run uv in a linked worktree, or add --no-sync --locked for read-only inspection in the main checkout.\n"
      PYTHON_PROJECT_EXECUTABLES = %w[
        mutmut
        pyright
        pytest
        python
        python3
        ruff
      ].freeze
      MAIN_CHECKOUT_REASON =
        "runs git in the main checkout from a linked worktree, which Claude Code refuses. From the worktree, run git fetch origin, then read with git show origin/<branch>:<path> or git ls-tree origin/<branch>."
      SHELL_EDIT_REASON =
        "edits files through an in-place shell command. Use Edit for existing files or Write for new files and complete rewrites. A scratch file passes when every file is named by its literal path under /tmp or /private/tmp."
      SHELL_REDIRECT_REASON =
        "redirects shell output to a file. Use Edit for existing files or Write for new files and complete rewrites. Redirect temporary output to a literal path under /tmp or /private/tmp."
      PRODUCTION_EXEC_MESSAGE =
        "BLOCKED: kubectl exec runs Ruby (rails, rake, ruby, irb) in a production pod, which is the user's to run. Show the user the exact command instead. For another cluster, name it literally with --context.\n"
      ATTRIBUTION =
        /co-authored-by:.*(?:anthropic|claude)|(?:(?:anthropic|claude).*)co-authored-by:|generated with.*claude code/i

      def self.evaluate(context)
        decision = named("unsupported-shell", UnsupportedShell.call(context))
        decision ||= named("git", Git.call(context))
        decision ||=
          named("unsupported-shell", UnsupportedShell.script(context))
        decision ||= named("shell-edit", ShellEdit.call(context))
        decision ||= named("production-exec", ProductionExec.call(context))
        decision ||= named("devenv", Devenv.call(context))
        decision ||= named("change-writing", ChangeWriting.call(context))
        decision ||= named("merge-request", MergeRequest.call(context))
        decision ||= named("commit", Commit.call(context))
        decision ||= named("attribution", Attribution.call(context))
        decision ||= named("prose-lint", ProseLint.call(context))
        decision ||= named("cold-read", ColdRead.call(context))
        decision ||= named("worktree", Worktree.call(context))
        decision ||= approval_decision(context)
        decision || Decision.new(status: 0, message: "")
      end

      def self.named(policy, decision)
        decision.policy = policy if decision
        decision
      end

      def self.blocked(context, reason)
        Decision.new(
          status: 2,
          message: "BLOCKED: '#{context.command}' #{reason}\n"
        )
      end

      def self.description_files(command)
        arguments = command.arguments
        options =
          if command.argv in ["gh", "pr", "create" | "edit", *]
            %w[-F --body-file]
          else
            %w[--description-file]
          end
        files =
          arguments.each_with_index.filter_map do |argument, index|
            option, value = argument.split("=", 2)
            value || arguments.at(index + 1) if options.include?(option)
          end
        if command.argv in ["mr-describe", _, description, *]
          files << description
        end
        files.map { |file| File.expand_path(file, command.directory) }
      end

      def self.help?(command)
        command.arguments.any? do |argument|
          argument == "--help" || argument == "-h"
        end
      end

      def self.written_commit?(command)
        return false if command.git_subcommand != "commit" || help?(command)

        arguments = command.git_arguments
        reuses =
          arguments.any? do |argument|
            %w[--fixup -C --reuse-message].include?(argument) ||
              argument.start_with?("--fixup=", "--reuse-message=")
          end
        !reuses &&
          (!arguments.include?("--no-edit") || gives_message?(arguments))
      end

      def self.gives_message?(arguments)
        arguments.any? do |argument|
          argument.start_with?("--message", "--file") ||
            argument.match?(/\A-[^-CSctu]*[Fm]/)
        end
      end

      def self.worktree_creation_message(context)
        case context.host
        when "codex"
          "BLOCKED: run agent-worktree create <name> and use the returned path as the working directory.\n"
        when "pi"
          PI_WORKTREE_MESSAGE
        else
          CLAUDE_WORKTREE_MESSAGE
        end
      end

      def self.worktree_switch_reason(context)
        case context.host
        when "codex"
          "uses git switch or checkout inside a linked worktree. Use agent-worktree create <name> for another branch or git restore for files."
        when "pi"
          "uses git switch or checkout inside a linked worktree. Use enter_worktree for another branch or git restore for files."
        else
          "uses git switch or checkout inside a linked worktree. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"<worktree name>\"} for another branch, or use git restore for files."
        end
      end

      def self.worktree_entry_message(context, target)
        worktree = File.basename(target)
        case context.host
        when "codex"
          "BLOCKED: set the working directory to #{target} and rerun the command without cd.\n"
        when "pi"
          "BLOCKED: this session runs in #{context.cwd}. Use the enter_worktree tool with name #{worktree} to create or reuse the worktree, then rerun the command without cd.\n"
        else
          "BLOCKED: this session runs in #{context.cwd}. Call EnterWorktree with {\"name\":\"#{worktree}\"} to create or reuse the worktree; if it reports \"Already in a worktree session\", call ExitWorktree with {\"action\":\"keep\"} first. Then rerun the command without cd.\n"
        end
      end

      def self.require_go(context, policy, reason, proactive: false)
        context.approvals << Approval.new(
          policy: policy,
          reason: reason,
          proactive: proactive
        )
        nil
      end

      def self.approval_decision(context)
        approvals = context.approvals
        return if approvals.empty?

        reasons = approvals.map(&:reason)
        proactive = approvals.one? && approvals.first.proactive
        if Facts.approve(
             context.facts,
             context.command,
             reasons,
             proactive: proactive
           )
          return
        end

        Decision.new(
          status: 2,
          policy: approvals.first.policy,
          message:
            "BLOCKED: '#{context.command}' #{reasons.uniq.join(" and ")}. Ask the user for exact 'go', then retry.\n"
        )
      end

      module UnsupportedShell
        def self.call(context)
          decision(context.program.error)
        end

        def self.script(context)
          decision(context.program.script_error)
        end

        def self.decision(error)
          return unless error

          Decision.new(
            status: 2,
            message:
              "BLOCKED: agent-guard cannot inspect this command: #{error}. Fix the syntax, or run the substituted command first and write its result into this command literally.\n"
          )
        end

        private_class_method :decision
      end

      module Git
        EVERYTHING = %w[. ./ :/].freeze
        PUSH_VALUE_OPTIONS = %w[
          -o
          --push-option
          --repo
          --receive-pack
          --exec
        ].freeze

        def self.call(context)
          context.program.commands.each do |command|
            decision =
              case command.git_subcommand
              when "checkout", "switch"
                branch_switch_decision(context, command)
              when "commit"
                commit_decision(context, command)
              when "push"
                push_decision(context, command)
              when nil
                description_decision(context, command)
              end
            decision ||= discard_decision(context, command)
            return decision if decision
          end
          nil
        end

        def self.description_decision(context, command)
          unless command.argv in ["glab", "mr", "create" | "update", *arguments]
            return
          end
          unless arguments.any? { |argument|
                   argument == "-d" || argument == "--description" ||
                     argument.start_with?("--description=")
                 }
            return
          end

          Policies.blocked(
            context,
            "passes an MR description inline. Use mr-describe <iid> <file> to update one, or --description-file <file> in the required creation script."
          )
        end

        def self.branch_switch_decision(context, command)
          return if command.git_arguments.intersect?(%w[-- --ours --theirs])
          return unless linked_worktree?(command.directory)

          Policies.blocked(context, Policies.worktree_switch_reason(context))
        end

        def self.commit_decision(context, command)
          skips =
            command.git_arguments.any? do |argument|
              argument == "--no-verify" || argument.match?(/\A-[^-CFScmtu]*n/)
            end
          return unless skips

          Policies.blocked(
            context,
            "skips commit hooks with --no-verify. Fix what the hooks report, then commit again."
          )
        end

        def self.push_decision(context, command)
          if command.git_arguments.any? { |argument|
               argument == "--force" || argument.match?(/\A(?:-[^-]*f|\+)/)
             }
            return(
              Policies.blocked(
                context,
                "is a force push. Use --force-with-lease after an amend or rebase on a feature branch."
              )
            )
          end
          if command.git_arguments.any? { |argument|
               %w[--delete --mirror --prune].include?(argument) ||
                 argument.match?(/\A(?:-[^-]*d|:)/)
             }
            return(
              Policies.require_go(context, "git", "deletes remote branches")
            )
          end

          directory = command.directory
          arguments = command.git_arguments
          refspecs = push_positionals(arguments).drop(1)
          refspecs = ["HEAD"] if refspecs.empty?
          branches =
            refspecs.map do |refspec|
              if %w[HEAD @].include?(refspec)
                GitRepository.branch(directory)
              else
                refspec
              end
            end
          if arguments.include?("--all") || arguments.include?("--branches") ||
               branches.any? { |branch|
                 protected = protected_branch(branch)
                 protected && !chattermill_main?(directory, protected)
               }
            Policies.require_go(
              context,
              "git",
              "pushes a protected branch",
              proactive: true
            )
          end
        end

        def self.discard_decision(context, command)
          hard_reset =
            command.git_subcommand == "reset" &&
              command.git_arguments.include?("--hard")
          label =
            case command.git_subcommand
            when "reset"
              if hard_reset && GitRepository.tracked_changes?(command.directory)
                "git reset --hard"
              end
            when "clean"
              if forced?(command.git_arguments)
                if command.git_arguments.include?("-fd")
                  "git clean -fd"
                else
                  "git clean -f"
                end
              end
            when "checkout"
              everything = command.git_arguments.intersect?(EVERYTHING)
              if (everything || forced?(command.git_arguments)) &&
                   GitRepository.tracked_changes?(command.directory)
                everything ? "git checkout \\." : "git checkout -f"
              end
            when "switch"
              arguments = command.git_arguments
              if (
                   forced?(arguments) || arguments.include?("--discard-changes")
                 ) && GitRepository.tracked_changes?(command.directory)
                "git switch -f"
              end
            when "restore"
              arguments = command.git_arguments
              unstages_only =
                (arguments & %w[--staged -S]).any? &&
                  (arguments & %w[--worktree -W]).empty?
              if arguments.intersect?(EVERYTHING) && !unstages_only &&
                   GitRepository.tracked_changes?(command.directory)
                "git restore \\."
              end
            end
          label ||= "reset --hard" if !hard_reset &&
            command
              .words
              .each_cons(2)
              .any? { |left, right| left == "reset" && right == "--hard" }
          return unless label

          Policies.require_go(
            context,
            "git",
            "matches dangerous pattern '#{label}'",
            proactive: hard_reset
          )
        end

        def self.forced?(arguments)
          arguments.any? do |argument|
            argument == "--force" || argument.match?(/\A-[^-]*f/)
          end
        end

        def self.push_positionals(arguments)
          positionals = []
          value = false
          arguments.each do |argument|
            if value
              value = false
            elsif PUSH_VALUE_OPTIONS.include?(argument)
              value = true
            elsif !argument.start_with?("-")
              positionals << argument
            end
          end
          positionals
        end

        def self.protected_branch(argument)
          match =
            %r{(?:\A|[:/])(?:refs/heads/)?(?<branch>master|main)\z}.match(
              argument
            )
          match && match["branch"]
        end

        def self.chattermill_main?(directory, branch)
          branch == "main" &&
            File.basename(GitRepository.current(directory).root) ==
              "chattermill"
        end

        def self.linked_worktree?(cwd)
          repository = GitRepository.current(cwd)
          return false if repository.root.empty?

          !repository.root.eql?(repository.main_root)
        end

        private_class_method :description_decision,
                             :branch_switch_decision,
                             :commit_decision,
                             :push_decision,
                             :discard_decision,
                             :forced?,
                             :push_positionals,
                             :protected_branch,
                             :chattermill_main?,
                             :linked_worktree?
        private_constant :PUSH_VALUE_OPTIONS, :EVERYTHING
      end

      module ShellEdit
        TEMPORARY = %w[/tmp/ /private/tmp/].freeze
        SCRIPT_GIVEN = /\A(-[0-9A-Za-z]*[ef]|--expression|--file)/
        SCRIPT_TAKEN = /#{SCRIPT_GIVEN}\z/

        def self.call(context)
          reason =
            if context.program.output_paths.any? { |path| !safe_output?(path) }
              SHELL_REDIRECT_REASON
            elsif context.program.commands.any? do |command|
                  in_place?(command) && !scratch?(command)
                end
              SHELL_EDIT_REASON
            end
          return unless reason

          if context.host == "codex"
            reason =
              "edits files through the shell. Use apply_patch for manual edits or a literal path under /tmp or /private/tmp for scratch files."
          end
          Policies.blocked(context, reason)
        end

        def self.safe_output?(path)
          path == "/dev/null" ||
            (scratch_path?(path) && !path.match?(%r{[*?\[\]{}]|/\.\.\z}))
        end

        def self.in_place?(command)
          case command.executable
          when "sed"
            command.arguments.any? do |argument|
              argument == "--in-place" || argument.start_with?("--in-place=") ||
                argument.match?(/\A-[A-Za-z]*i/)
            end
          when "perl"
            command.arguments.any? do |argument|
              argument.match?(/\A-[^-CDEFIMemx]*i/)
            end
          end
        end

        def self.scratch?(command)
          arguments = command.arguments
          files =
            [nil, *arguments].each_cons(2)
              .filter_map do |option, argument|
                plain = !argument.empty? && !argument.start_with?("-")
                argument if plain && !SCRIPT_TAKEN.match?(option)
              end
          files = files.drop(1) if arguments.grep(SCRIPT_GIVEN).empty?
          files.any? && files.all? { |file| scratch_path?(file) }
        end

        def self.scratch_path?(path)
          path.start_with?(*TEMPORARY) && !path.match?(%r{\$|/\.\./})
        end

        private_class_method :in_place?,
                             :scratch?,
                             :scratch_path?,
                             :safe_output?
        private_constant :TEMPORARY, :SCRIPT_GIVEN, :SCRIPT_TAKEN
      end

      module ProductionExec
        RUBY = %w[irb rails rake ruby].freeze

        def self.call(context)
          if context.program.commands.any? { |command| blocked?(command) }
            Decision.new(status: 2, message: PRODUCTION_EXEC_MESSAGE)
          end
        end

        def self.blocked?(command)
          arguments = command.arguments
          exec = arguments.index("exec")
          File.basename(command.executable.to_s) == "kubectl" && exec &&
            production?(arguments) &&
            arguments.drop(exec).join(" ").split(/[^\w.-]/).intersect?(RUBY)
        end

        def self.production?(arguments)
          named = arguments.index("--context")
          cluster =
            if named
              arguments.at(named + 1)
            else
              arguments
                .find { |argument| argument.start_with?("--context=") }
                &.delete_prefix("--context=")
            end
          cluster.nil? || cluster.start_with?("production", "$")
        end

        private_class_method :blocked?, :production?
        private_constant :RUBY
      end

      module Devenv
        def self.call(context)
          started = Facts.devenv_roots(context.facts)
          worktrees = "#{context.home}/Code/worktrees/"
          context.program.commands.each do |command|
            directory = command.directory
            if command.interrupts_services?
              root = GitRepository.current(directory).root
              if owned_by_another?(context, root)
                return(
                  Decision.new(
                    status: 2,
                    message:
                      "BLOCKED: another session owns services in #{root}.\n"
                  )
                )
              end
              started -= [root] if command.stops_services?
            end
            message =
              if unsafe_uv_run?(command) &&
                   protected_python_checkout?(context.home, directory)
                MAIN_CHECKOUT_UV_MESSAGE
              elsif directory.start_with?(worktrees)
                worktree_message(context, command, started)
              end
            return Decision.new(status: 2, message: message) if message
          end
          nil
        end

        def self.owned_by_another?(context, root)
          AgentHooks::Worktree.owned_by_another?(
            context.home,
            root,
            context.event["session_id"]
          )
        end

        def self.worktree_message(context, command, started)
          directory = command.directory
          if python_project_command?(command)
            PYTHON_DEVENV_MESSAGE if python_project?(directory)
          elsif command.starts_services?
            unless command.arguments.intersect?(%w[-d --detach])
              return DEVENV_DETACH_MESSAGE
            end

            root = GitRepository.current(directory).root
            if root.empty? || !root.eql?(File.realpath(directory))
              DEVENV_ROOT_MESSAGE
            elsif started.include?(root) && !owned_by_another?(context, root)
              DEVENV_RUNNING_MESSAGE
            end
          end
        end

        def self.protected_python_checkout?(home, directory)
          return false unless File.exist?(home)

          repository = GitRepository.current(directory)
          root = repository.root
          code = "#{File.realpath(home)}/Code/"
          return false unless root.start_with?(code)
          return false if root.start_with?("#{code}worktrees/")

          repository.main_root == root && python_project_files?(root, directory)
        end

        def self.python_project?(directory)
          root = GitRepository.current(directory).root
          File.file?("#{root}/devenv.nix") &&
            python_project_files?(root, directory)
        end

        def self.python_project_files?(root, directory)
          directories = [root]
          File
            .realpath(directory)
            .delete_prefix(root)
            .split("/") { |part| directories << "#{directories.last}/#{part}" }
          directories.any? do |parent|
            %w[pyproject.toml uv.lock].any? do |marker|
              File.file?("#{parent}/#{marker}")
            end
          end
        end

        def self.unsafe_uv_run?(command)
          arguments = command.arguments
          File.basename(command.executable.to_s) == "uv" &&
            arguments.first == "run" &&
            !%w[--help -h].include?(arguments.at(1)) &&
            !(arguments.include?("--no-sync") && arguments.include?("--locked"))
        end

        def self.python_project_command?(command)
          return false if command.wrapper == "devenv"

          executable = File.basename(command.executable.to_s)
          return !command.arguments.first.eql?("tool") if executable == "uv"

          PYTHON_PROJECT_EXECUTABLES.include?(executable)
        end

        private_class_method :owned_by_another?,
                             :worktree_message,
                             :protected_python_checkout?,
                             :python_project?,
                             :python_project_files?,
                             :unsafe_uv_run?,
                             :python_project_command?
      end

      module ChangeWriting
        ARTIFACT_FILE_TOOLS = %w[
          Artifact
          mcp__claude-artifacts__publish_files
        ].freeze
        ARTIFACT_PAGE_TOOLS = %w[
          mcp__claude-artifacts__edit_version
          mcp__claude-artifacts__publish_version
        ].freeze
        PAGE_EXTENSIONS = %w[.html .htm .md].freeze
        PROSE_OPTIONS = %w[
          -t
          --title
          -d
          --description
          --description-file
          -b
          --body
          -F
          --body-file
        ].freeze

        def self.publishes?(command)
          return false if Policies.help?(command)

          case command.argv
          in ["glab", "mr", "edit" | "update", *] | ["gh", "pr", "edit", *]
            command.arguments.any? do |argument|
              PROSE_OPTIONS.include?(argument.split("=").first)
            end
          else
            command.argv in
              ["glab", "mr", "create", *] | ["gh", "pr", "create", *] |
                ["mr-describe", _, _, *]
          end
        end

        def self.call(context)
          artifact = artifact_prose?(context.event)
          publishes =
            context.program.commands.any? { |command| publishes?(command) }
          commit =
            context.program.commands.any? do |command|
              Policies.written_commit?(command)
            end
          unless artifact || linear_publication?(context.event) || publishes ||
                   commit
            return
          end
          edited =
            publishes &&
              Facts.description_edited?(
                context.facts,
                context.program.commands.flat_map do |command|
                  Policies.description_files(command)
                end
              )
          if !Facts.change_writing?(context.facts) || edited
            return(
              missing_skill(context, "change-writing", CHANGE_WRITING_MESSAGE)
            )
          end
          if publishes && !Facts.merge_request?(context.facts)
            missing_skill(context, "merge-request", MERGE_REQUEST_SKILL_MESSAGE)
          end
        end

        def self.missing_skill(context, name, message)
          if context.host == "codex"
            message =
              "BLOCKED: run cat ~/.agents/skills/#{name}/SKILL.md as a standalone command and apply the skill before retrying.\n"
          end
          Decision.new(status: 2, message: message)
        end

        def self.linear_publication?(event)
          LINEAR_WRITE.match?(event.fetch("tool_name", nil)) &&
            event
              .fetch("tool_input")
              .keys
              .any? { |key| LINEAR_PROSE_KEYS.include?(key) }
        end

        def self.artifact_prose?(event)
          tool = event["tool_name"]
          return true if ARTIFACT_PAGE_TOOLS.include?(tool)
          return false unless ARTIFACT_FILE_TOOLS.include?(tool)

          input = event.fetch("tool_input")
          return false if input["asset"]

          input.key?("file_path") || input.key?("edits") ||
            published_paths(input["files"]).any? do |path|
              PAGE_EXTENSIONS.include?(File.extname(path))
            end
        end

        def self.published_paths(files)
          case files
          in Hash
            files.keys
          in Array
            files.map { |file| file["as"] || file.fetch("path") }
          else
            []
          end
        end

        private_class_method :missing_skill,
                             :linear_publication?,
                             :artifact_prose?,
                             :published_paths
        private_constant :PROSE_OPTIONS,
                         :PAGE_EXTENSIONS,
                         :ARTIFACT_FILE_TOOLS,
                         :ARTIFACT_PAGE_TOOLS
      end

      module MergeRequest
        def self.call(context)
          creates =
            context.program.commands.select { |command| create?(command) }
          if creates.any? { |command| !command.script }
            return Decision.new(status: 2, message: MR_SCRIPT_MESSAGE)
          end
          if creates.any? { |command|
               !command.arguments.include?("--squash-before-merge=false")
             }
            Decision.new(status: 2, message: MR_SQUASH_MESSAGE)
          end
        end

        def self.create?(command)
          !Policies.help?(command) && command.argv in [
            "glab",
            "mr",
            "create",
            *
          ]
        end

        private_class_method :create?
      end

      module Commit
        LIST_MARKER = /\A *(?:[*-]|\d+\.) +/
        TRAILER = /\A[A-Z][A-Za-z]*(?:-[A-Za-z]+)+: /
        VERBATIM = /\A(?: {4}|[|>])/
        URL = %r{\A *(?:(?:[*-]|\d+\.) +)?https?://\S+\z}

        def self.call(context)
          context.program.commands.each do |command|
            next unless Policies.written_commit?(command)

            decision = message_decision(command)
            return decision if decision
          end
          nil
        end

        def self.message_decision(command)
          path = message_path(command.git_arguments)
          if path.nil? || path == "-"
            return Decision.new(status: 2, message: COMMIT_FILE_MESSAGE)
          end
          file = File.expand_path(path, command.directory)
          unless File.file?(file)
            return(
              Decision.new(
                status: 2,
                message:
                  "BLOCKED: agent-guard checks the commit message before the command runs, so #{path} must already exist at a literal path. Write the message file first, then run git commit -F with that literal path in a separate command.\n"
              )
            )
          end
          message = File.read(file)
          wrapped = rewrap(message)
          File.write(file, wrapped) unless wrapped == message
          problems = problems(wrapped)
          return if problems.empty?

          Decision.new(
            status: 2,
            message:
              "BLOCKED: fix the commit message: #{problems.join("; ")}.\n"
          )
        end

        def self.message_path(arguments)
          arguments.each_with_index do |argument, index|
            if argument.start_with?("--file=")
              return argument.delete_prefix("--file=")
            end
            if argument == "--file" || /\A-[a-zA-Z]*F\z/.match?(argument)
              return arguments.at(index + 1)
            end
          end
          nil
        end

        def self.rewrap(message)
          return message if message.include?("```")

          head = message.lines(chomp: true).take(2)
          paragraphs = []
          message
            .lines(chomp: true)
            .drop(2)
            .each do |line|
              if paragraphs.any? && continues?(paragraphs.last.last, line)
                paragraphs.last << line
              else
                paragraphs << [line]
              end
            end
          paragraphs.each { |paragraph| head.concat(wrap(paragraph)) }
          head.join("\n") + (message.end_with?("\n") ? "\n" : "")
        end

        def self.continues?(previous, line)
          return false if previous.empty? || line.empty?
          return false if LIST_MARKER.match?(line) || TRAILER.match?(line)

          line[/\A */].length == margin(previous).length
        end

        def self.wrap(paragraph)
          first = paragraph.first
          return paragraph if paragraph.all? { |line| line.length <= 72 }
          return paragraph if VERBATIM.match?(first) || TRAILER.match?(first)

          lines = []
          line = margin(first)
          room = false
          paragraph
            .join(" ")
            .delete_prefix(line)
            .split do |word|
              if room && line.length + 1 + word.length > 72
                lines << line
                line = " " * margin(first).length
                room = false
              end
              line += room ? " #{word}" : word
              room = true
            end
          lines << line
        end

        def self.margin(line)
          line[LIST_MARKER] || line[/\A */]
        end

        def self.problems(message)
          subject, separator, *body = message.lines(chomp: true)
          return ["the message is empty"] unless subject

          problems = []
          unless /\A[[:upper:]]/.match?(subject)
            problems << "the subject does not start with a capital letter"
          end
          if subject.length > 50
            problems << "the subject has #{subject.length} characters (at most 50)"
          end
          problems << "the subject ends with a period" if subject.end_with?(".")
          unless separator.nil? || separator.empty?
            problems << "line 2 is not blank"
          end
          body
            .each
            .with_index(3) do |line, number|
              next if line.length <= 72 || URL.match?(line)

              problems << "line #{number} has #{line.length} characters (at most 72)"
            end
          problems
        end

        private_class_method :message_decision,
                             :rewrap,
                             :continues?,
                             :wrap,
                             :margin,
                             :problems
        private_constant :LIST_MARKER, :TRAILER, :VERBATIM, :URL
      end

      module Attribution
        def self.call(context)
          texts =
            context.program.commands.flat_map do |command|
              contents = prose_files(command).map { |path| File.read(path) }
              if command.git_subcommand == "commit"
                contents << (
                  command.script ? File.read(command.script) : context.command
                )
              end
              contents
            end
          if texts.any? { |text| ATTRIBUTION.match?(text) }
            Decision.new(status: 2, message: ATTRIBUTION_MESSAGE)
          end
        end

        def self.prose_files(command)
          files = Policies.description_files(command)
          if command.git_subcommand == "commit"
            message = Commit.message_path(command.git_arguments)
            files << File.expand_path(message, command.directory) if message
          end
          files.select { |path| File.file?(path) }
        end
      end

      module ProseLint
        ALERT = /:(?<line>\d+):\d+:[\w.]+:(?<message>.*)\z/

        def self.call(context)
          return unless context.lint

          alerts =
            context.program.commands.flat_map do |command|
              Attribution
                .prose_files(command)
                .flat_map { |path| alerts(path, context.lint) }
            end
          return if alerts.empty?

          Decision.new(
            status: 2,
            message:
              "BLOCKED: the change-writing linter rejects this prose:\n#{alerts.join}Revise it, then retry.\n"
          )
        end

        def self.alerts(path, lint)
          output, error, status =
            if path.end_with?(".md")
              Open3.capture3(lint, path)
            else
              Open3.capture3(lint, stdin_data: File.read(path))
            end
          name = File.basename(path)
          alerts =
            output
              .lines(chomp: true)
              .filter_map { |line| ALERT.match(line) }
              .map { |alert| "- #{name}:#{alert[:line]} #{alert[:message]}\n" }
          return alerts if status.success? || alerts.any?

          "- #{name}: the linter failed: #{error.chomp}\n"
        rescue SystemCallError
          []
        end

        private_class_method :alerts
        private_constant :ALERT
      end

      module ColdRead
        def self.call(context)
          files =
            context
              .program
              .commands
              .reject { |command| command.git_subcommand }
              .flat_map { |command| Attribution.prose_files(command) }
          unread =
            files.reject do |path|
              AgentHooks::ColdRead.read?(context.home, path)
            end
          unless unread.empty?
            return(
              Decision.new(
                status: 2,
                message:
                  "BLOCKED: no fresh reader has read #{unread.join(", ")} since its last edit. Run mr-cold-read <file>, apply the cuts and fixes you agree with, and rerun it after any edit. Show the user the findings you left unapplied when you present the description.\n"
              )
            )
          end

          unpresented =
            files.select { |path| Facts.unpresented?(context.facts, path) }
          if unpresented.empty?
            publications =
              context.program.commands.count do |command|
                ChangeWriting.publishes?(command)
              end
            return if publications.zero?
            if publications > 1
              return(
                Policies.blocked(
                  context,
                  "publishes more than one MR or PR. Present and approve each separately."
                )
              )
            end
            return(
              Policies.require_go(
                context,
                "cold-read",
                "publishes an MR or PR",
                proactive: true
              )
            )
          end

          Decision.new(
            status: 2,
            message:
              "BLOCKED: present #{unpresented.join(", ")} with the destination and any unapplied findings, then wait for exact 'go'.\n"
          )
        end
      end

      module Worktree
        def self.call(context)
          return enter(context) if context.event["tool_name"] == "EnterWorktree"

          context.program.commands.each do |command|
            unless command.git_subcommand == "worktree" &&
                     command.git_arguments.first == "remove"
              next
            end
            target =
              command
                .git_arguments
                .drop(1)
                .find { |word| !word.start_with?("-") }
            next unless target
            root = ShellCommand.expand(target, context.home, command.directory)
            repository =
              File.basename(GitRepository.current(command.directory).main_root)
            held =
              AgentHooks::Worktree
                .service_roots(context.home)
                .find do |path|
                  path == root ||
                    (
                      File.dirname(path) ==
                        "#{context.home}/Code/worktrees/#{repository}" &&
                        path.end_with?("/#{target}")
                    )
                end
            if held
              return(
                Policies.blocked(
                  context,
                  "would remove #{held} before service cleanup. Keep the worktree and branch until the last session stops devenv."
                )
              )
            end
          end

          typed = context.program.commands.reject(&:script)
          if typed.any? { |command|
               command.git_subcommand == "worktree" &&
                 command.git_arguments.first == "add" &&
                 !other_repository_worktree?(context, command)
             }
            return(
              Decision.new(
                status: 2,
                message: Policies.worktree_creation_message(context)
              )
            )
          end

          if !context.host.eql?("pi") &&
               typed.any? { |command|
                 command.git? && main_checkout?(context, command.directory)
               }
            return Policies.blocked(context, MAIN_CHECKOUT_REASON)
          end

          typed.each do |command|
            next unless command.changes_directory?

            normalized = command.directory
            root = "#{context.home}/Code/worktrees/"
            next unless normalized.start_with?(root)

            repository, worktree =
              normalized[root.length, normalized.length].split("/")
            next unless worktree

            target = "#{root}#{repository}/#{worktree}"
            if context.cwd == target || context.cwd.start_with?("#{target}/")
              next
            end
            session = context.repository.main_root
            next unless File.basename(session) == repository

            return(
              Decision.new(
                status: 2,
                message: Policies.worktree_entry_message(context, target)
              )
            )
          end
          nil
        end

        def self.enter(context)
          path = context.event.fetch("tool_input")["path"]
          return unless path

          root = "#{context.home}/Code/worktrees/"
          target = ShellCommand.expand(path, context.home, context.cwd)
          return unless target.start_with?(root)

          repository, worktree = target[root.length, target.length].split("/")
          session = context.repository
          if repository == File.basename(session.main_root)
            unless session.root == session.main_root
              return(
                Decision.new(
                  status: 2,
                  message:
                    "BLOCKED: this session already runs in the worktree #{context.cwd}, and EnterWorktree takes no path outside .claude/worktrees. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"#{worktree}\"}.\n"
                )
              )
            end
            return(
              Decision.new(
                status: 0,
                message: "",
                output: {
                  "hookSpecificOutput" => {
                    "hookEventName" => "PreToolUse",
                    "permissionDecision" => "allow",
                    "updatedInput" => {
                      "name" => worktree
                    }
                  }
                }
              )
            )
          end

          Decision.new(
            status: 2,
            message:
              "BLOCKED: #{target} belongs to #{repository}, and EnterWorktree enters only this session's repository. Work there with cd #{target}.\n"
          )
        end

        def self.other_repository_worktree?(context, command)
          repository = command.directory
          main_root = GitRepository.current(repository).main_root
          return false if main_root == context.repository.main_root

          root = "#{context.home}/Code/worktrees/#{File.basename(main_root)}/"
          command.git_arguments.any? do |argument|
            path = ShellCommand.expand(argument, context.home, repository)
            path.start_with?(root) &&
              %r{\A[^/]+\z}.match?(path[root.length, path.length])
          end
        end

        def self.main_checkout?(context, directory)
          main = context.repository.main_root
          !context.repository.root.eql?(main) &&
            GitRepository.current(directory).root == main
        end

        private_class_method :enter,
                             :other_repository_worktree?,
                             :main_checkout?
      end

      private_constant :CLAUDE_WORKTREE_MESSAGE,
                       :PI_WORKTREE_MESSAGE,
                       :CHANGE_WRITING_MESSAGE,
                       :MERGE_REQUEST_SKILL_MESSAGE,
                       :ATTRIBUTION_MESSAGE,
                       :COMMIT_FILE_MESSAGE,
                       :MR_SCRIPT_MESSAGE,
                       :MR_SQUASH_MESSAGE,
                       :DEVENV_DETACH_MESSAGE,
                       :DEVENV_ROOT_MESSAGE,
                       :DEVENV_RUNNING_MESSAGE,
                       :PYTHON_DEVENV_MESSAGE,
                       :PYTHON_PROJECT_EXECUTABLES,
                       :MAIN_CHECKOUT_REASON,
                       :SHELL_EDIT_REASON,
                       :SHELL_REDIRECT_REASON,
                       :PRODUCTION_EXEC_MESSAGE,
                       :ATTRIBUTION,
                       :LINEAR_WRITE,
                       :LINEAR_PROSE_KEYS,
                       :UnsupportedShell,
                       :Git,
                       :ShellEdit,
                       :ProductionExec,
                       :Devenv,
                       :ChangeWriting,
                       :MergeRequest,
                       :Commit,
                       :Attribution,
                       :ProseLint,
                       :ColdRead,
                       :Worktree
    end

    private_constant :Decision, :Approval, :Context, :Policies
  end
end
