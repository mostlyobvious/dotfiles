module AgentHooks
  module Guard
    Decision =
      Struct.new(:status, :message, :policy, :output, keyword_init: true)
    Context =
      Struct.new(
        :event,
        :home,
        :command,
        :cwd,
        :repository,
        :program,
        :facts,
        keyword_init: true
      )

    module Policies
      CLAUDE_WORKTREE_MESSAGE =
        "BLOCKED: call EnterWorktree with {\"name\":\"<worktree name>\"} instead of git worktree add so every command starts in the worktree. For another repository's worktree, run git -C <repository> worktree add ~/Code/worktrees/<repository name>/<name>.\n"
      PI_WORKTREE_MESSAGE =
        "BLOCKED: use the enter_worktree tool instead of git worktree add so the session moves to the worktree. For another repository's worktree, run git -C <repository> worktree add ~/Code/worktrees/<repository name>/<name>.\n"
      CHANGE_WRITING_MESSAGE =
        "BLOCKED: commit messages, MR/PR descriptions, artifacts, and Linear prose require the change-writing skill first: invoke it with the Skill tool (pi: read its SKILL.md). For an MR/PR description, invoke it again after the latest description edit.\n"
      MERGE_REQUEST_SKILL_MESSAGE =
        "BLOCKED: MR/PR descriptions require the merge-request skill first: invoke it with the Skill tool (pi: read its SKILL.md).\n"
      LINT = "change-writing-lint"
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
        "edits files through an in-place shell command. Use Edit for existing files or Write for new files and complete rewrites."
      ATTRIBUTION =
        /co-authored-by:.*(?:anthropic|claude)|(?:(?:anthropic|claude).*)co-authored-by:|generated with.*claude code/i

      def self.evaluate(context)
        decision = named("unsupported-shell", UnsupportedShell.call(context))
        decision ||= named("git", Git.call(context))
        decision ||=
          named("unsupported-shell", UnsupportedShell.script(context))
        decision ||= named("shell-edit", ShellEdit.call(context))
        decision ||= named("devenv", Devenv.call(context))
        decision ||= named("change-writing", ChangeWriting.call(context))
        decision ||= named("merge-request", MergeRequest.call(context))
        decision ||= named("commit", Commit.call(context))
        decision ||= named("attribution", Attribution.call(context))
        decision ||= named("prose-lint", ProseLint.call(context))
        decision ||= named("cold-read", ColdRead.call(context))
        decision ||= named("worktree", Worktree.call(context))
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

      def self.script_commands(context, command)
        script_program(context, command)&.commands || []
      end

      def self.script_program(context, command)
        script =
          if command.shell?
            command.arguments.find { |argument| !argument.start_with?("-") }
          else
            command.executable
          end
        return unless script&.end_with?(".sh")

        path =
          File.expand_path(
            script.sub(%r{\A~/}, "#{context.home}/"),
            context.cwd
          )
        return unless File.file?(path)

        ShellCommand.parse(File.read(path))
      end

      def self.written_commit?(command)
        command.git_subcommand == "commit" &&
          command.git_arguments.none? do |argument|
            %w[--no-edit --fixup -C --reuse-message].include?(argument) ||
              argument.start_with?("--fixup=", "--reuse-message=")
          end
      end

      def self.worktree_creation_message(context)
        if context.event.key?("host")
          PI_WORKTREE_MESSAGE
        else
          CLAUDE_WORKTREE_MESSAGE
        end
      end

      def self.worktree_switch_reason(context)
        if context.event.key?("host")
          "uses git switch or checkout inside a linked worktree. Use enter_worktree for another branch or git restore for files."
        else
          "uses git switch or checkout inside a linked worktree. Call ExitWorktree with {\"action\":\"keep\"}, then EnterWorktree with {\"name\":\"<worktree name>\"} for another branch, or use git restore for files."
        end
      end

      def self.worktree_entry_message(context, worktree)
        if context.event.key?("host")
          "BLOCKED: this session runs in #{context.cwd}. Use the enter_worktree tool with name #{worktree} to create or reuse the worktree, then rerun the command without cd.\n"
        else
          "BLOCKED: this session runs in #{context.cwd}. Call EnterWorktree with {\"name\":\"#{worktree}\"} to create or reuse the worktree; if it reports \"Already in a worktree session\", call ExitWorktree with {\"action\":\"keep\"} first. Then rerun the command without cd.\n"
        end
      end

      def self.unless_go(context, reason, proactive: false)
        if Facts.approve(context.facts, context.command, proactive: proactive)
          return
        end

        Decision.new(
          status: 2,
          message:
            "BLOCKED: '#{context.command}' #{reason} Ask the user for exact 'go', then retry unchanged.\n"
        )
      end

      module UnsupportedShell
        def self.call(context)
          decision(context.program.error)
        end

        def self.script(context)
          decision(
            context
              .program
              .commands
              .filter_map do |command|
                Policies.script_program(context, command)&.error
              end
              .first
          )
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
        PUSH_VALUE_OPTIONS = %w[
          -o
          --push-option
          --repo
          --receive-pack
          --exec
        ].freeze

        def self.call(context)
          context
            .program
            .commands
            .flat_map do |command|
              [command] + Policies.script_commands(context, command)
            end
            .each do |command|
              decision = worktree_decision(context, command)
              return decision if decision

              decision = description_decision(context, command)
              return decision if decision

              decision = branch_switch_decision(context, command)
              return decision if decision

              decision = commit_decision(context, command)
              return decision if decision

              decision = push_decision(context, command)
              return decision if decision

              decision = discard_decision(context, command)
              return decision if decision
            end
          nil
        end

        def self.worktree_decision(context, command)
          return unless command.git_subcommand == "worktree"
          return unless command.git_arguments.first == "add"

          dotfiles = "#{context.home}/Code/dotfiles"
          directory = git_directory(context, command)
          unless directory == dotfiles ||
                   directory.start_with?("#{dotfiles}/") ||
                   command.words.any? { |word|
                     %r{(?:Code|worktrees)/dotfiles}.match?(word)
                   }
            return
          end

          Policies.blocked(
            context,
            "adds a worktree to dotfiles. Edit dotfiles in its main checkout instead."
          )
        end

        def self.description_decision(context, command)
          case command.argv
          in ["glab", "mr", "create" | "update", *arguments]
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
          else
          end
        end

        def self.branch_switch_decision(context, command)
          return unless %w[switch checkout].include?(command.git_subcommand)
          return unless linked_worktree?(git_directory(context, command))

          Policies.blocked(context, Policies.worktree_switch_reason(context))
        end

        def self.commit_decision(context, command)
          return unless command.git_subcommand == "commit"
          return unless command.git_arguments.include?("--no-verify")

          Policies.blocked(
            context,
            "skips commit hooks with --no-verify. Fix what the hooks report, then commit again."
          )
        end

        def self.push_decision(context, command)
          return unless command.git_subcommand == "push"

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
            return Policies.unless_go(context, "deletes remote branches.")
          end

          directory = git_directory(context, command)
          repository = GitRepository.current(directory)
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
                 protected && !chattermill_main?(repository, protected)
               }
            Policies.unless_go(
              context,
              "pushes a protected branch.",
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
              if hard_reset &&
                   GitRepository.tracked_changes?(
                     git_directory(context, command)
                   )
                "git reset --hard"
              end
            when "clean"
              if command.git_arguments.any? { |argument|
                   argument.match?(/\A-[^-]*f/)
                 }
                if command.git_arguments.include?("-fd")
                  "git clean -fd"
                else
                  "git clean -f"
                end
              end
            when "checkout"
              "git checkout \\." if command.git_arguments.include?(".")
            when "restore"
              "git restore \\." if command.git_arguments.include?(".")
            end
          label ||= "reset --hard" if !hard_reset &&
            command
              .words
              .each_cons(2)
              .any? { |left, right| left == "reset" && right == "--hard" }
          return unless label

          Policies.unless_go(
            context,
            "matches dangerous pattern '#{label}'.",
            proactive: hard_reset
          )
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

        def self.chattermill_main?(repository, branch)
          File.basename(repository.root) == "chattermill" && branch == "main"
        end

        def self.git_directory(context, command)
          directory = command.git_directory
          return context.cwd unless directory

          expanded = directory.sub(%r{\A(?:~|\$HOME)/}, "#{context.home}/")
          File.expand_path(expanded, context.cwd)
        end

        def self.linked_worktree?(cwd)
          repository = GitRepository.current(cwd)
          return false if repository.root.empty?

          !repository.root.eql?(repository.main_root)
        end

        private_class_method :worktree_decision,
                             :description_decision,
                             :branch_switch_decision,
                             :commit_decision,
                             :push_decision,
                             :discard_decision,
                             :push_positionals,
                             :protected_branch,
                             :chattermill_main?,
                             :git_directory,
                             :linked_worktree?
        private_constant :PUSH_VALUE_OPTIONS
      end

      module ShellEdit
        def self.call(context)
          edit =
            context.program.commands.any? do |command|
              case command.executable
              when "sed"
                command.arguments.any? do |argument|
                  argument == "--in-place" ||
                    argument.start_with?("--in-place=") ||
                    argument.start_with?("-i")
                end
              when "perl"
                command.arguments.any? do |argument|
                  argument.match?(/\A-[0-9A-Za-z]*i[0-9A-Za-z]*\z/)
                end
              end
            end
          if edit
            Decision.new(
              status: 2,
              message: "BLOCKED: '#{context.command}' #{SHELL_EDIT_REASON}\n"
            )
          end
        end
      end

      module Devenv
        def self.call(context)
          if protected_main_checkout?(context) &&
               python_project_files?(context) &&
               context.program.commands.any? { |command|
                 unsafe_uv_run?(command)
               }
            return Decision.new(status: 2, message: MAIN_CHECKOUT_UV_MESSAGE)
          end

          worktrees = "#{context.home}/Code/worktrees/"
          return unless context.cwd.start_with?(worktrees)

          if python_project?(context) &&
               context.program.commands.any? { |command|
                 python_project_command?(command)
               }
            return Decision.new(status: 2, message: PYTHON_DEVENV_MESSAGE)
          end

          started =
            Facts.devenv_roots(context.facts).include?(context.repository.root)
          context.program.commands.each do |command|
            next unless command.executable == "devenv"

            started = false if command.arguments.first == "down"
            next unless command.arguments.first == "up"

            unless command.arguments.include?("-d")
              return Decision.new(status: 2, message: DEVENV_DETACH_MESSAGE)
            end
            unless context.repository.root == File.realpath(context.cwd)
              return Decision.new(status: 2, message: DEVENV_ROOT_MESSAGE)
            end
            if started
              return Decision.new(status: 2, message: DEVENV_RUNNING_MESSAGE)
            end
          end
          nil
        end

        def self.protected_main_checkout?(context)
          root = context.repository.root
          return false unless File.exist?(context.home)

          code = "#{File.realpath(context.home)}/Code/"
          return false unless root.start_with?(code)
          return false if root.start_with?("#{code}worktrees/")
          return false if root == "#{code}dotfiles"

          context.repository.main_root == root
        end

        def self.python_project?(context)
          File.file?("#{context.repository.root}/devenv.nix") &&
            python_project_files?(context)
        end

        def self.python_project_files?(context)
          root = context.repository.root
          directories = [root]
          File
            .realpath(context.cwd)
            .delete_prefix(root)
            .split("/") { |part| directories << "#{directories.last}/#{part}" }
          directories.any? do |directory|
            %w[pyproject.toml uv.lock].any? do |marker|
              File.file?("#{directory}/#{marker}")
            end
          end
        end

        def self.unsafe_uv_run?(command)
          arguments = uv_run_arguments(command)
          arguments &&
            !(arguments.include?("--no-sync") && arguments.include?("--locked"))
        end

        def self.uv_run_arguments(command)
          executable = File.basename(command.executable.to_s)
          if executable == "uv" && command.arguments.first == "run"
            return command.arguments
          end
          return unless executable == "devenv"
          unless command
                   .arguments
                   .each_cons(2)
                   .any? { |nested, subcommand|
                     File.basename(nested) == "uv" && subcommand == "run"
                   }
            return
          end

          command.arguments
        end

        def self.python_project_command?(command)
          executable = File.basename(command.executable.to_s)
          return !command.arguments.first.eql?("tool") if executable == "uv"

          PYTHON_PROJECT_EXECUTABLES.include?(executable)
        end

        private_class_method :protected_main_checkout?,
                             :python_project?,
                             :python_project_files?,
                             :unsafe_uv_run?,
                             :uv_run_arguments,
                             :python_project_command?
      end

      module ChangeWriting
        def self.call(context)
          merge_request =
            lambda do |command|
              case command.argv
              in ["glab", "mr", "create" | "edit" | "update", *]
                true
              in ["gh", "pr", "create" | "edit", *]
                true
              in ["mr-describe", _, _, *]
                true
              else
                false
              end
            end

          artifact =
            context.event["tool_name"] == "Artifact" &&
              context.event.fetch("tool_input").fetch("action", "publish") ==
                "publish"
          publishes =
            context.program.commands.any? do |command|
              merge_request.call(command) ||
                Policies.script_commands(context, command).any?(&merge_request)
            end
          commit =
            context.program.commands.any? do |command|
              Policies.written_commit?(command)
            end
          unless artifact || linear_publication?(context.event) || publishes ||
                   commit
            return
          end
          unless Facts.change_writing?(context.facts) &&
                   !(
                     publishes &&
                       Facts.description_edited?(
                         context.facts,
                         description(context)
                       )
                   )
            return Decision.new(status: 2, message: CHANGE_WRITING_MESSAGE)
          end
          if publishes && !Facts.merge_request?(context.facts)
            Decision.new(status: 2, message: MERGE_REQUEST_SKILL_MESSAGE)
          end
        end

        def self.description(context)
          command =
            context.program.commands.find do |candidate|
              candidate.executable == "mr-describe"
            end
          path = command&.arguments&.at(1)
          File.expand_path(path, context.cwd) if path
        end

        def self.linear_publication?(event)
          LINEAR_WRITE.match?(event.fetch("tool_name", nil)) &&
            event
              .fetch("tool_input")
              .keys
              .any? { |key| LINEAR_PROSE_KEYS.include?(key) }
        end

        private_class_method :description, :linear_publication?
      end

      module MergeRequest
        def self.call(context)
          if context.program.commands.any? { |command| create?(command) }
            return Decision.new(status: 2, message: MR_SCRIPT_MESSAGE)
          end

          context.program.commands.each do |command|
            creates =
              Policies
                .script_commands(context, command)
                .select { |inner| create?(inner) }
            if creates.any? { |inner|
                 !inner.arguments.include?("--squash-before-merge=false")
               }
              return Decision.new(status: 2, message: MR_SQUASH_MESSAGE)
            end
          end
          nil
        end

        def self.create?(command)
          case command.argv
          in ["glab", "mr", "create", *]
            true
          else
            false
          end
        end

        private_class_method :create?
      end

      module Commit
        def self.call(context)
          command =
            context.program.commands.find do |candidate|
              Policies.written_commit?(candidate)
            end
          return unless command

          path = message_path(command.git_arguments)
          if path.nil? || path == "-"
            return Decision.new(status: 2, message: COMMIT_FILE_MESSAGE)
          end
          file = File.expand_path(path, context.cwd)
          unless File.file?(file)
            return(
              Decision.new(
                status: 2,
                message:
                  "BLOCKED: agent-guard checks the commit message before the command runs, so #{path} must already exist at a literal path. Write the message file first, then run git commit -F with that literal path in a separate command.\n"
              )
            )
          end
          problems = problems(File.read(file))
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
              next if line.length <= 72

              problems << "line #{number} has #{line.length} characters (at most 72)"
            end
          problems
        end

        private_class_method :problems
      end

      module Attribution
        def self.call(context)
          texts =
            context.program.commands.flat_map do |command|
              contents =
                prose_files(command, context).map { |path| File.read(path) }
              contents << context.command if command.git_subcommand == "commit"
              contents
            end
          if texts.any? { |text| ATTRIBUTION.match?(text) }
            Decision.new(status: 2, message: ATTRIBUTION_MESSAGE)
          end
        end

        def self.prose_files(command, context)
          files = description_files(command)
          case command.argv
          in ["mr-describe", _, description, *]
            files << description
          else
            nil
          end
          if command.git_subcommand == "commit"
            message = Commit.message_path(command.git_arguments)
            files << message if message
          end
          Policies
            .script_commands(context, command)
            .each { |inner| files.concat(description_files(inner)) }
          files
            .map { |file| File.expand_path(file, context.cwd) }
            .select { |path| File.file?(path) }
        end

        def self.description_files(command)
          arguments = command.arguments
          arguments.each_with_index.filter_map do |argument, index|
            if argument == "--description-file"
              arguments.at(index + 1)
            elsif argument.start_with?("--description-file=")
              argument.delete_prefix("--description-file=")
            end
          end
        end

        private_class_method :description_files
      end

      module ProseLint
        ALERT = /:(?<line>\d+):\d+:[\w.]+:(?<message>.*)\z/

        def self.call(context)
          alerts =
            context.program.commands.flat_map do |command|
              Attribution
                .prose_files(command, context)
                .flat_map { |path| alerts(path) }
            end
          return if alerts.empty?

          Decision.new(
            status: 2,
            message:
              "BLOCKED: the change-writing linter rejects this prose:\n#{alerts.join}Revise it, then retry.\n"
          )
        end

        def self.alerts(path)
          output, error, status =
            if path.end_with?(".md")
              Open3.capture3(LINT, path)
            else
              Open3.capture3(LINT, stdin_data: File.read(path))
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
              .flat_map { |command| Attribution.prose_files(command, context) }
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
          return if unpresented.empty?

          Decision.new(
            status: 2,
            message:
              "BLOCKED: the user has not replied since the fresh reader read #{unpresented.join(", ")}. Present the description with the findings you left unapplied, then publish after the user replies.\n"
          )
        end
      end

      module Worktree
        def self.call(context)
          return enter(context) if context.event["tool_name"] == "EnterWorktree"

          if context.program.commands.any? { |command|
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

          unless context.event.key?("host")
            directory = context.cwd
            context.program.commands.each do |command|
              if command.executable == "cd"
                directory =
                  expand(
                    command.arguments.first || "~/",
                    context.home,
                    directory
                  )
              elsif command.git? &&
                    main_checkout?(
                      context,
                      expand(
                        command.git_directory.to_s,
                        context.home,
                        directory
                      )
                    )
                return Policies.blocked(context, MAIN_CHECKOUT_REASON)
              end
            end
          end

          context.program.commands.each do |command|
            next unless command.executable == "cd"

            path = command.arguments.first
            next unless path
            normalized =
              path.sub("$HOME", context.home).sub("~/", "#{context.home}/")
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
                message: Policies.worktree_entry_message(context, worktree)
              )
            )
          end
          nil
        end

        def self.enter(context)
          path = context.event.fetch("tool_input")["path"]
          return unless path

          root = "#{context.home}/Code/worktrees/"
          target = expand(path, context.home, context.cwd)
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
          directory = command.git_directory
          return false unless directory

          repository = expand(directory, context.home, context.cwd)
          main_root = GitRepository.current(repository).main_root
          return false if main_root == context.repository.main_root

          root = "#{context.home}/Code/worktrees/#{File.basename(main_root)}/"
          command.git_arguments.any? do |argument|
            path = expand(argument, context.home, repository)
            path.start_with?(root) &&
              %r{\A[^/]+\z}.match?(path[root.length, path.length])
          end
        end

        def self.main_checkout?(context, directory)
          main = context.repository.main_root
          !context.repository.root.eql?(main) &&
            GitRepository.current(directory).root == main
        end

        def self.expand(path, home, cwd)
          File.expand_path(path.sub(%r{\A(?:~|\$HOME)/}, "#{home}/"), cwd)
        end

        private_class_method :enter,
                             :other_repository_worktree?,
                             :main_checkout?,
                             :expand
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
                       :ATTRIBUTION,
                       :LINEAR_WRITE,
                       :LINEAR_PROSE_KEYS,
                       :UnsupportedShell,
                       :Git,
                       :ShellEdit,
                       :Devenv,
                       :ChangeWriting,
                       :MergeRequest,
                       :Commit,
                       :Attribution,
                       :ProseLint,
                       :ColdRead,
                       :LINT,
                       :Worktree
    end

    private_constant :Decision, :Context, :Policies
  end
end
