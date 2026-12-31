require "json"
require "open3"

module AgentHooks
  module ShellCommand
    SHFMT = "shfmt"
    SHELLS = %w[bash sh zsh].freeze
    INSPECTED = (%w[cd devenv gh git glab mr-describe perl sed] + SHELLS).freeze
    READ_ONLY = {
      "git" => %w[
        blame
        cat-file
        describe
        diff
        log
        ls-files
        ls-tree
        merge-base
        rev-list
        rev-parse
        shortlog
        show
        status
      ],
      "glab" => %w[view diff list],
      "gh" => %w[view diff list]
    }.freeze
    DEVENV_OPTION_VALUES = {
      "--user-config" => 1,
      "--from" => 1,
      "-o" => 2,
      "--override-input" => 2,
      "-O" => 2,
      "--option" => 2,
      "-j" => 1,
      "--max-jobs" => 1,
      "-u" => 1,
      "--cores" => 1,
      "-s" => 1,
      "--system" => 1,
      "--nix-option" => 2,
      "-P" => 1,
      "--profile" => 1,
      "--shell" => 1,
      "--secretspec-provider" => 1,
      "--secretspec-profile" => 1,
      "--trace-to" => 1,
      "--tui" => 1
    }.freeze
    ENV_OPTION_VALUES = {
      "-u" => 1,
      "--unset" => 1,
      "-C" => 1,
      "--chdir" => 1
    }.freeze
    SUDO_OPTION_VALUES = {
      "-C" => 1,
      "-D" => 1,
      "--chdir" => 1,
      "-g" => 1,
      "--group" => 1,
      "-p" => 1,
      "--prompt" => 1,
      "-u" => 1,
      "--user" => 1
    }.freeze
    TIMEOUT_OPTION_VALUES = {
      "-k" => 1,
      "--kill-after" => 1,
      "-s" => 1,
      "--signal" => 1
    }.freeze
    # Git ignores an alias named like one of its own commands.
    GIT_COMMANDS =
      (
        READ_ONLY.fetch("git") +
          %w[checkout clean commit push reset restore switch worktree]
      ).freeze
    GIT_VALUE_OPTIONS = %w[
      -C
      -c
      --attr-source
      --config-env
      --git-dir
      --namespace
      --work-tree
    ].freeze
    STATIC = %w[Lit SglQuoted DblQuoted ParamExp].freeze
    SUBSHELLS = %w[Subshell CmdSubst ProcSubst].freeze
    MARKER = "$(...)"

    Program =
      Struct.new(
        :commands,
        :output_paths,
        :error,
        :script_error,
        keyword_init: true
      )
    Invocation =
      Struct.new(
        :words,
        :dynamic,
        :script,
        :wrapper,
        :scope,
        :directory,
        :proven,
        :outer_env_directory,
        keyword_init: true
      ) do
        ASSIGNMENT = /\A[A-Za-z_][A-Za-z0-9_]*=/

        def argv
          words = command_entries.map(&:first)
          name = File.basename(words.first.to_s)
          words[0] = name if INSPECTED.include?(name)
          %w[gh glab].include?(name) ? canonical_request(words) : words
        end

        def wrapped
          start =
            case argv.take(3)
            in ["command" | "exec" | "nohup", *]
              1
            in ["sudo", *]
              after_options(command_entries.drop(1), SUDO_OPTION_VALUES)
            in ["timeout", *]
              after_options(command_entries.drop(1), TIMEOUT_OPTION_VALUES) + 1
            in ["devenv", "shell" | "exec", *]
              after_options(command_entries.drop(2), DEVENV_OPTION_VALUES)
            else
              nil
            end
          return unless start

          inner = command_entries.drop(start)
          return if inner.empty? || inner.first.first.start_with?("-")

          Invocation.new(
            words: inner.map(&:first),
            dynamic: inner.map(&:last),
            wrapper: wrapper == "devenv" ? wrapper : executable,
            outer_env_directory: env_directory
          )
        end

        def executable
          argv.first
        end

        def arguments
          argv.drop(1)
        end

        def git?
          executable == "git"
        end

        def git_subcommand
          return unless git?

          git_parts.first
        end

        def git_arguments
          return [] unless git?

          git_parts.drop(1)
        end

        def expand_subcommand(expansion)
          self.words =
            argv.take(argv.length - git_parts.length) + expansion +
              git_arguments
          self.dynamic = []
        end

        def starts_services?
          argv in ["devenv", "up", *] | ["devenv", "processes", "up", *]
        end

        def stops_services?
          argv in ["devenv", "down", *] | ["devenv", "processes", "down", *]
        end

        def interrupts_services?
          stops_services? || (argv in ["devenv", "processes", "stop", *])
        end

        def changes_directory?
          executable == "cd"
        end

        def target
          if changes_directory?
            arguments.first || "~/"
          elsif git?
            arguments
              .take(arguments.length - git_parts.length)
              .each_cons(2)
              .filter_map { |option, value| value if option == "-C" }
              .last
          end
        end

        def env_directory
          prefix = words.take(words.length - command_entries.length)
          separate =
            prefix
              .each_cons(2)
              .filter_map do |option, value|
                value if %w[-C --chdir].include?(option)
              end
          attached =
            prefix
              .select { |word| word.start_with?("--chdir=") }
              .map { |word| word.delete_prefix("--chdir=") }
          (separate + attached).last || outer_env_directory
        end

        def dynamic?
          dynamic.any?
        end

        def dynamic_executable?
          command_entries.first&.last
        end

        def inspected?
          name = executable.to_s
          name.end_with?(".sh") || INSPECTED.include?(File.basename(name))
        end

        def reads_only?
          literal = lambda { |count| command_entries.take(count).none?(&:last) }
          case [File.basename(executable.to_s), *arguments]
          in ["git", *]
            subcommand = git_parts.first
            literal.call(argv.length - git_parts.length + 1) &&
              READ_ONLY.fetch("git").include?(subcommand)
          in ["glab" | "gh" => tool, _, action, *]
            literal.call(3) && READ_ONLY.fetch(tool).include?(action)
          else
            false
          end
        end

        def shell?
          SHELLS.include?(File.basename(executable.to_s))
        end

        def inline_source
          return unless shell?

          index = arguments.index { |argument| argument.match?(/\A-[^-]*c/) }
          arguments.at(index + 1) if index
        end

        private

        def command_entries
          remaining = words.zip(dynamic)
          while (word = remaining.first&.first) &&
                  (word == "env" || ASSIGNMENT.match?(word))
            remaining.shift
            if word == "env"
              remaining = without_options(remaining, ENV_OPTION_VALUES)
            end
          end
          return remaining unless File.basename(word.to_s) == "devenv"

          [remaining.first] +
            without_options(remaining.drop(1), DEVENV_OPTION_VALUES)
        end

        def canonical_request(words)
          remaining = words.dup
          named = []
          while named.length < 3 && (word = remaining.shift)
            if %w[-R --repo].include?(word)
              remaining.shift
            elsif !word.start_with?("-R", "--repo=")
              named << word
            end
          end
          named[2] = "create" if named[2] == "new"
          named + remaining
        end

        def after_options(entries, values)
          rest = without_options(entries, values)
          argv.length - rest.length + (rest.first&.first == "--" ? 1 : 0)
        end

        def without_options(entries, values)
          remaining = entries.dup
          while (option = remaining.first&.first) && option.start_with?("-") &&
                  option != "--"
            remaining.shift(1 + values.fetch(option, 0))
          end
          remaining
        end

        def git_parts
          remaining = arguments.dup
          while (option = remaining.first) && option.start_with?("-") &&
                  option != "--help"
            remaining.shift(GIT_VALUE_OPTIONS.include?(option) ? 2 : 1)
          end
          remaining
        end
      end

    def self.parse(source, cwd: nil, home: nil)
      return Program.new(commands: [], output_paths: []) unless source

      program = parse_source(source, nil)
      return program unless cwd

      program = with_scripts(program, cwd, home, [])
      directories = { "" => cwd }
      program.commands.each do |command|
        from = command.script ? cwd : entered(directories, command.scope)
        from = expand(command.env_directory.to_s, home, from)
        command.directory = expand(command.target.to_s, home, from)
        if command.changes_directory?
          directories[command.scope] = command.directory
        end
        expand_alias(command)
      end
      program
    end

    def self.expand_alias(command)
      name = command.git_subcommand
      return if name.nil? || GIT_COMMANDS.include?(name)

      output, _, status =
        Open3.capture3(
          "git",
          "-C",
          command.directory,
          "config",
          "--get",
          "alias.#{name}"
        )
      return if !status.success? || output.start_with?("!")

      expansion = parse_source("git #{output}", nil).commands.first
      command.expand_subcommand(expansion.arguments) if expansion
    end

    def self.entered(directories, scope)
      directories[scope] || entered(directories, scope.sub(%r{[^/]+/\z}, ""))
    end

    def self.expand(path, home, cwd)
      File.expand_path(path.sub(%r{\A(?:~|\$HOME)/}, "#{home}/"), cwd)
    end

    def self.parse_source(source, script)
      output, error, status =
        Open3.capture3(SHFMT, "--to-json", stdin_data: source)
      unless status.success?
        return(
          Program.new(
            commands: [],
            output_paths: [],
            error: "the shell parser reports #{error.chomp}"
          )
        )
      end

      program(JSON.parse(output), script)
    rescue SystemCallError => error
      Program.new(
        commands: [],
        output_paths: [],
        error: "the shell parser is unavailable (#{error})"
      )
    end

    def self.program(tree, script)
      commands = []
      output_paths = []
      mark_proven(tree["Stmts"]) unless script
      collect(tree, commands, output_paths, "")
      commands =
        commands.map do |command|
          inner = innermost(command)
          inner.script = script
          inner.scope = command.scope
          inner.proven = command.proven
          inner
        end
      inline =
        commands.each_with_index.filter_map do |command, index|
          command.inline_source&.then do |source|
            inner = parse_source(source, script)
            inner.commands.each do |nested|
              nested.wrapper = "devenv" if command.wrapper == "devenv"
              nested.scope = "#{command.scope}inline-#{index}/#{nested.scope}"
              nested.proven = false unless command.proven
            end
            inner
          end
        end
      Program.new(
        commands: commands + inline.flat_map(&:commands),
        output_paths: output_paths + inline.flat_map(&:output_paths),
        error:
          (
            commands.filter_map { |command| reason(command) } +
              inline.filter_map(&:error)
          ).first
      )
    end

    # Marks each call that must have succeeded for the statements to succeed.
    def self.mark_proven(statements)
      last = Array(statements).last
      return if last.nil? || last.key?("Negated") || last.key?("Background")

      command = last["Cmd"]
      return unless command

      case command.fetch("Type")
      when "CallExpr"
        command["Proven"] = true
      when "Subshell", "Block"
        mark_proven(command.fetch("Stmts"))
      when "BinaryCmd"
        if command.fetch("Op") == "&&"
          mark_proven([command.fetch("X")])
          mark_proven([command.fetch("Y")])
        end
      end
    end

    def self.innermost(command)
      inner = command.wrapped
      inner ? innermost(inner) : command
    end

    def self.with_scripts(program, cwd, home, seen)
      scripts =
        program.commands.filter_map do |command|
          path = script_path(command, cwd, home)
          next if path.nil? || seen.include?(path)

          seen << path
          with_scripts(parse_source(File.read(path), path), cwd, home, seen)
        end
      Program.new(
        commands: program.commands + scripts.flat_map(&:commands),
        output_paths: program.output_paths + scripts.flat_map(&:output_paths),
        error: program.error,
        script_error:
          scripts.filter_map { |inner| inner.error || inner.script_error }.first
      )
    end

    def self.script_path(command, cwd, home)
      script =
        if command.shell?
          command.arguments.find { |argument| !argument.start_with?("-") }
        else
          command.executable
        end
      return unless script&.end_with?(".sh")

      path = expand(script, home, cwd)
      path if File.file?(path)
    end

    def self.collect(node, commands, output_paths, scope)
      case node
      when Hash
        if SUBSHELLS.include?(node["Type"])
          scope = "#{scope}#{node.fetch("Pos").fetch("Offset")}/"
        end
        commands << invocation(node, scope) if node["Type"] == "CallExpr"
        output_paths.concat(
          Array(node["Redirs"]).filter_map { |r| output_path(r) }
        )
        node.each_value do |child|
          collect(child, commands, output_paths, scope)
        end
      when Array
        node.each { |child| collect(child, commands, output_paths, scope) }
      end
    end

    def self.output_path(redirect)
      op = redirect.fetch("Op")
      return unless %w[> >> >| <> &> &>> >&].include?(op)

      parts = redirect.fetch("Word").fetch("Parts")
      return if parts.length == 1 && parts.first["Type"] == "ProcSubst"

      path = text(parts)
      return if op == ">&" && path.match?(/\A(?:\d+-? | -)\z/x)

      path
    end

    def self.invocation(node, scope)
      parts =
        Array(node["Assigns"]).map { |assign| assignment(assign) } +
          Array(node["Args"]).map { |word| word.fetch("Parts") }
      Invocation.new(
        words: parts.map { |part| text(part) },
        dynamic: parts.map { |part| dynamic?(part) },
        scope: scope,
        proven: node.fetch("Proven", false)
      )
    end

    def self.assignment(assign)
      name = assign.fetch("Name").fetch("Value")
      value = assign["Value"]
      [{ "Type" => "Lit", "Value" => "#{name}=" }] +
        Array(value && value.fetch("Parts"))
    end

    def self.text(parts)
      parts
        .map do |part|
          case part.fetch("Type")
          when "Lit"
            part.fetch("Value").gsub(/\\(.)/, '\1')
          when "SglQuoted"
            part["Value"]
          when "DblQuoted"
            text(Array(part["Parts"]))
          when "ParamExp"
            "$#{part.fetch("Param").fetch("Value")}"
          else
            MARKER
          end
        end
        .join
    end

    def self.dynamic?(node)
      case node
      when Hash
        (node.key?("Type") && !STATIC.include?(node.fetch("Type"))) ||
          dynamic?(node.values)
      when Array
        node.any? { |child| dynamic?(child) }
      end
    end

    def self.reason(command)
      return unless command.dynamic?
      if command.dynamic_executable?
        return "the command name comes from a substitution"
      end
      return if !command.inspected? || command.reads_only?

      "#{File.basename(command.executable)} takes a value from a substitution"
    end

    private_class_method :entered,
                         :expand_alias,
                         :parse_source,
                         :mark_proven,
                         :innermost,
                         :with_scripts,
                         :script_path,
                         :collect,
                         :output_path,
                         :invocation,
                         :assignment,
                         :text,
                         :dynamic?,
                         :reason
    private_constant :SHFMT,
                     :SHELLS,
                     :INSPECTED,
                     :DEVENV_OPTION_VALUES,
                     :ENV_OPTION_VALUES,
                     :SUDO_OPTION_VALUES,
                     :TIMEOUT_OPTION_VALUES,
                     :GIT_COMMANDS,
                     :GIT_VALUE_OPTIONS,
                     :STATIC,
                     :SUBSHELLS,
                     :MARKER,
                     :Program,
                     :Invocation
  end
  private_constant :ShellCommand
end
