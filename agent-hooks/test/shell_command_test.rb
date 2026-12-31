require "minitest/autorun"
require "mutant/minitest/coverage"
require "tmpdir"
require_relative "../lib/agent_hooks/shell_command"

module AgentHooks
  class ShellCommandTest < Minitest::Test
    cover "AgentHooks::ShellCommand*"
    cover "AgentHooks::ShellCommand.invocation"
    cover "AgentHooks::ShellCommand.parse"
    cover "AgentHooks::ShellCommand.program"
    cover "AgentHooks::ShellCommand.script_path"

    def test_assignments_and_env_prefix_stay_in_words_but_leave_argv
      command = parse("FOO=1 env BAR=2 git -C /r push").commands.first

      assert_equal %w[FOO=1 env BAR=2 git -C /r push], command.words
      assert_equal %w[git -C /r push], command.argv
      assert_equal "push", command.git_subcommand
    end

    {
      "a flag" => "git --no-pager push origin topic",
      "a setting" => "git -c push.default=current push origin topic",
      "a setting from the environment" =>
        "git --config-env push.default=MODE push origin topic",
      "a repository and its files" =>
        "git --git-dir /r/.git --work-tree /r push origin topic",
      "an attached repository" => "git --git-dir=/r/.git push origin topic",
      "a namespace" => "git --namespace team push origin topic",
      "an attribute source" => "git --attr-source HEAD push origin topic"
    }.each do |name, source|
      define_method("test_git_options_with_#{name.tr(" ", "_")}_are_skipped") do
        command = parse(source).commands.first

        assert_equal "push", command.git_subcommand
        assert_equal %w[origin topic], command.git_arguments
      end
    end

    {
      "the new alias" => "gh pr new --draft",
      "a repository before the noun" => "gh -R o/r pr create --draft",
      "a repository before the verb" => "gh pr --repo o/r create --draft",
      "attached repositories" => "gh -Ro/r pr --repo=o/r new --draft"
    }.each do |name, source|
      define_method("test_#{name.tr(" ", "_")}_still_reads_as_pr_create") do
        assert_equal %w[gh pr create --draft], parse(source).commands.first.argv
      end
    end

    def test_a_repository_after_the_verb_stays_an_argument
      assert_equal %w[glab mr view 318 -R o/r],
                   parse("glab mr view 318 -R o/r").commands.first.argv
    end

    def test_git_help_about_a_subcommand_does_not_run_it
      assert_equal "--help",
                   parse("git --help push").commands.first.git_subcommand
    end

    def test_git_with_only_options_has_no_subcommand
      assert_nil parse("git --version").commands.first.git_subcommand
    end

    {
      "the session directory by default" => ["git status", "/work"],
      "the directory named with -C" => ["git -C /r push", "/r"],
      "the directory named with -C among other options" => [
        "git -C /r --no-pager -c a.b=c push",
        "/r"
      ],
      "the session directory when git gets other options" => [
        "git -c a.b=c push",
        "/work"
      ],
      "a relative -C from the session directory" => [
        "git -C r push",
        "/work/r"
      ],
      "a -C under the home directory" => ["git -C ~/r push", "/home/r"],
      "a -C under $HOME" => ["git -C $HOME/r push", "/home/r"],
      "the directory given to env with -C" => ["env -C /r make", "/r"],
      "the directory given to env with --chdir" => [
        "env --chdir /r make",
        "/r"
      ],
      "the directory attached to env --chdir" => ["env --chdir=/r make", "/r"],
      "an env directory under home" => ["env -C ~/r make", "/home/r"],
      "the env directory among assignments" => [
        "FOO=1 env -i -C /r BAR=2 make",
        "/r"
      ],
      "the env directory through a wrapper" => ["env -C /r sudo make", "/r"],
      "a relative -C from the env directory" => [
        "env -C /r git -C s push",
        "/r/s"
      ],
      "a relative env directory from the one entered" => [
        "cd /r; env -C s make",
        "/r/s"
      ],
      "the directory entered before it" => ["cd /r && git push", "/r"],
      "a relative -C from the directory entered" => [
        "cd /r; git -C s push",
        "/r/s"
      ],
      "the session directory after another command's -C" => [
        "git -C /r status; git push",
        "/work"
      ],
      "the home directory after a bare cd" => ["cd && git push", "/home"],
      "the last directory entered" => ["cd /r; cd s; git push", "/r/s"],
      "the directory entered inside its subshell" => [
        "cd /r; (cd s && git push)",
        "/r/s"
      ],
      "the directory held before a subshell" => [
        "cd /r; (cd s && make); git push",
        "/r"
      ],
      "the directory held before a substitution" => [
        "echo \"$(cd /r && pwd)\"; git push",
        "/work"
      ],
      "the directory around a nested subshell" => [
        "(cd /r; (cd s); git push)",
        "/r"
      ],
      "the directory entered around its subshell" => [
        "(cd /r; (git push))",
        "/r"
      ],
      "the directory held before another subshell" => [
        "true; (cd /r); (git push)",
        "/work"
      ],
      "the directory entered around its inline script" => [
        "(cd /r; bash -c 'git push')",
        "/r"
      ],
      "the directory held before a subshell in its inline script" => [
        "bash -c '(cd /r); git push'",
        "/work"
      ],
      "the directory held before an inline script" => [
        "bash -c 'cd /r'; bash -c 'git push'",
        "/work"
      ],
      "the directory entered inside its inline script" => [
        "cd /r; bash -c 'cd s && git push'",
        "/r/s"
      ]
    }.each do |name, (source, directory)|
      define_method("test_a_command_runs_in_#{name.tr(" ", "_")}") do
        program = ShellCommand.parse(source, cwd: "/work", home: "/home")

        assert_equal directory, program.commands.last.directory
      end
    end

    def test_a_script_runs_in_the_session_directory
      Dir.mktmpdir do |directory|
        File.write("#{directory}/a.sh", "cd /a\ngit -C r push\n")
        File.write("#{directory}/b.sh", "git push\n")
        program =
          ShellCommand.parse(
            "cd /r; sh a.sh; sh b.sh; git status",
            cwd: directory,
            home: "/home"
          )

        assert_equal [
                       %w[cd /r],
                       %w[sh /r],
                       %w[sh /r],
                       %w[git /r],
                       %w[cd /a],
                       ["git", "#{directory}/r"],
                       ["git", directory]
                     ],
                     program.commands.map { [it.executable, it.directory] }
      end
    end

    def test_cd_runs_in_the_directory_it_enters
      program = ShellCommand.parse("cd r", cwd: "/work", home: "/home")

      assert_equal "/work/r", program.commands.first.directory
    end

    {
      "a plain alias" => [
        "reset --hard",
        "git x HEAD",
        %w[git reset --hard HEAD]
      ],
      "an alias after other options" => [
        "reset --hard",
        "git --no-pager x HEAD",
        %w[git --no-pager reset --hard HEAD]
      ],
      "an alias with quoted words" => [
        "commit -m 'two words'",
        "git x",
        ["git", "commit", "-m", "two words"]
      ],
      "an alias that runs a shell command" => ["!make", "git x", %w[git x]],
      "an alias with an unclosed quote" => [
        "commit -m 'open",
        "git x",
        %w[git x]
      ],
      "an alias of another name" => ["status", "git other", %w[git other]]
    }.each do |name, (value, source, argv)|
      define_method("test_#{name.tr(" ", "_")}_is_read_as_git_reads_it") do
        with_alias("x", value) do |directory|
          program =
            ShellCommand.parse(
              "cd repo && #{source}",
              cwd: directory,
              home: "/"
            )

          assert_equal argv, program.commands.last.argv
        end
      end
    end

    def test_an_alias_cannot_rename_a_git_command
      with_alias("push", "status") do |directory|
        program =
          ShellCommand.parse("cd repo && git push", cwd: directory, home: "/")

        assert_equal %w[git push], program.commands.last.argv
      end
    end

    def test_only_an_unknown_git_subcommand_pays_for_an_alias_lookup
      Dir.mktmpdir do |directory|
        calls = "#{directory}/calls"
        File.write("#{directory}/git", <<~SH)
          #!/bin/sh
          echo "$*" >> #{calls}
          exit 1
        SH
        File.chmod(0o755, "#{directory}/git")
        path = ENV.fetch("PATH")
        ENV["PATH"] = "#{directory}:#{path}"

        ShellCommand.parse(
          "ls; git --version; git status; git x",
          cwd: "/work",
          home: "/home"
        )

        assert_equal ["-C /work config --get alias.x\n"], File.readlines(calls)
      ensure
        ENV["PATH"] = path
      end
    end

    def test_quoting_is_resolved_and_escapes_are_dropped
      command = parse(%q{printf 'a b' "c $d" \$\(e\) $'n\n'}).commands.first

      assert_equal ["printf", "a b", "c $d", "$(e)", "n\\n"], command.words
      refute command.dynamic?
    end

    def test_empty_strings_stay_as_empty_words
      assert_equal ["sed", "-i", "", "x", ""],
                   parse(%q{sed -i '' x ""}).commands.first.words
    end

    def test_parameter_expansion_renders_as_the_bare_variable
      assert_equal %w[cd $HOME/x],
                   parse("cd ${HOME:-/tmp}/x").commands.first.words
    end

    def test_substitutions_render_as_a_marker_and_their_commands_are_listed
      program = parse("printf \"$(date) x\" <(sort a) $((1 + 2))")

      assert_equal [
                     ["printf", "$(...) x", "$(...)", "$(...)"],
                     ["date"],
                     %w[sort a]
                   ],
                   program.commands.map(&:words)
      assert program.commands.first.dynamic?
      refute program.commands.first.dynamic_executable?
      assert_nil program.error
    end

    def test_array_assignment_renders_its_name
      command = parse("arr=(1 $(ls))").commands.first

      assert_equal ["arr="], command.words
      refute command.dynamic?
    end

    def test_a_part_the_guard_does_not_read_counts_as_a_substitution
      program = parse("git +(a)")

      assert_equal %w[git $(...)], program.commands.first.words
      assert_equal "git takes a value from a substitution", program.error
    end

    def test_a_script_is_read_only_when_the_working_directory_is_known
      Dir.mktmpdir do |directory|
        File.write("#{directory}/push.sh", "git push\n")

        assert_equal [["sh", "#{directory}/push.sh"]],
                     parse("sh #{directory}/push.sh").commands.map(&:words)
      end
    end

    def test_the_first_non_option_names_the_script_under_home
      Dir.mktmpdir do |home|
        script = "#{home}/publish.sh"
        File.write(script, "bash -c 'devenv down'\n")
        program =
          ShellCommand.parse("sh -e ~/publish.sh extra", cwd: "/", home: home)
        stop = program.commands.last

        assert_equal [script, %w[devenv down], false],
                     [stop.script, stop.words, stop.proven]
      end
    end

    def test_a_tool_without_a_command_needs_no_shell_parser
      path = ENV.fetch("PATH")
      ENV["PATH"] = ""
      program = parse(nil)

      assert_equal [], program.commands
      assert_equal [], program.output_paths
      assert_nil program.error
    ensure
      ENV["PATH"] = path
    end

    def test_commands_inside_functions_and_conditionals_are_listed
      program = parse("f() { git status; }; if true; then sed -n 1p x; fi")

      assert_equal [%w[git status], %w[true], %w[sed -n 1p x]],
                   program.commands.map(&:words)
    end

    def test_redirects_include_the_outer_command_and_inline_shell
      program = parse("echo summary > report; bash -c 'echo detail > detail'")

      assert_equal %w[report detail], program.output_paths
    end

    def test_commands_given_to_a_shell_with_c_are_listed
      program = parse("bash -lc 'git push; sed -i s/a/b/ x'")

      assert_equal [
                     ["bash", "-lc", "git push; sed -i s/a/b/ x"],
                     %w[git push],
                     %w[sed -i s/a/b/ x]
                   ],
                   program.commands.map(&:words)
      assert_nil program.error
    end

    def test_a_substitution_inside_a_shell_c_string_is_rejected
      assert_equal "git takes a value from a substitution",
                   parse(%q{sh -c 'git push "$(x)"'}).error
    end

    def test_a_later_shell_c_string_with_a_substitution_is_rejected
      assert_equal "git takes a value from a substitution",
                   parse(%q{bash -c true; sh -c 'git push "$(x)"'}).error
    end

    def test_a_substitution_given_to_a_shell_is_rejected
      assert_equal "bash takes a value from a substitution",
                   parse(%q{bash -c "$(curl x)"}).error
    end

    def test_a_shell_c_string_inside_devenv_keeps_the_devenv_wrapper
      program = parse("devenv shell -- bash -c 'ruff check && pytest -q'")

      assert_equal [%w[bash devenv], %w[ruff devenv], %w[pytest devenv]],
                   program.commands.map { [it.executable, it.wrapper] }
    end

    {
      "before the subcommand" => "devenv -q shell -- git push",
      "after the subcommand" => "devenv shell --quiet -- git push",
      "without a separator" => "devenv --no-tui shell -v git push",
      "with a value" => "devenv --profile ci shell -- git push",
      "with two values" => "devenv shell -O a:string b -- git push",
      "with an attached value" => "devenv --profile=ci shell -- git push"
    }.each do |name, source|
      define_method("test_devenv_options_#{name.tr(" ", "_")}_are_skipped") do
        command = parse(source).commands.first

        assert_equal %w[git push], command.words
        assert_equal "devenv", command.wrapper
      end
    end

    def test_a_devenv_shell_with_only_options_runs_no_command
      assert_equal [%w[devenv shell -q]],
                   parse("devenv -v shell -q").commands.map(&:argv)
    end

    def test_a_nested_shell_c_string_keeps_the_outermost_wrapper
      program = parse(%q(devenv shell -- sh -c "bash -c 'pytest -q'"))

      assert_equal %w[devenv devenv devenv], program.commands.map(&:wrapper)
    end

    {
      "outside an inline shell" => "devenv shell -- sh -c 'timeout 60 pytest'",
      "outside another wrapper" => "devenv shell -- timeout 60 pytest",
      "inside another wrapper" => "timeout 60 devenv shell -- pytest",
      "inside an inline shell" => "nohup sh -c 'devenv shell -- pytest'"
    }.each do |place, source|
      define_method("test_devenv_#{place.tr(" ", "_")}_stays_the_wrapper") do
        command = parse(source).commands.last

        assert_equal %w[pytest devenv], [command.executable, command.wrapper]
      end
    end

    def test_a_wrapper_inside_a_shell_c_string_wins_over_another_outer_one
      program = parse("command sh -c 'nohup pytest -q'")

      assert_equal [%w[sh command], %w[pytest nohup]],
                   program.commands.map { [it.executable, it.wrapper] }
    end

    {
      "timeout" => "timeout 60 git push",
      "timeout with options" => "timeout -k 5 --signal KILL -v 60 git push",
      "timeout with a separator" => "timeout -s KILL -- 60 git push",
      "sudo" => "sudo git push",
      "sudo as another user" => "sudo -n -u deploy -- git push",
      "sudo with an assignment" => "sudo GIT_TRACE=1 git push",
      "env without a variable" => "env -u GIT_DIR git push",
      "env with an empty environment" => "env -i HOME=/r git push"
    }.each do |name, source|
      define_method("test_#{name.tr(" ", "_")}_runs_the_command_it_names") do
        assert_equal %w[git push], parse(source).commands.first.argv
      end
    end

    {
      "timeout without a command" => %w[timeout 60],
      "sudo without a command" => %w[sudo -v]
    }.each do |name, words|
      define_method("test_#{name.tr(" ", "_")}_is_kept") do
        assert_equal words, parse(words.join(" ")).commands.first.argv
      end
    end

    def test_a_shell_c_string_outside_a_wrapper_has_none
      program = parse("bash -c 'pytest -q'; devenv shell -- ruff check")

      assert_equal [["bash", nil], %w[ruff devenv], ["pytest", nil]],
                   program.commands.map { [it.executable, it.wrapper] }
    end

    def test_a_shell_without_c_runs_no_inline_commands
      assert_equal [%w[zsh -x deploy.sh]],
                   parse("zsh -x deploy.sh").commands.map(&:words)
    end

    def test_parse_error_yields_no_commands
      program = parse("printf 'x")

      assert_equal [], program.commands
      assert_equal "the shell parser reports 1:8: reached EOF without closing quote `'`",
                   program.error
    end

    def test_missing_parser_yields_no_commands
      path = ENV.fetch("PATH")
      ENV["PATH"] = ""
      program = parse("printf x")

      assert_equal [], program.commands
      assert_equal "the shell parser is unavailable (No such file or directory - shfmt)",
                   program.error
    ensure
      ENV["PATH"] = path
    end

    def test_a_command_without_a_shell_c_string_runs_the_parser_once
      Dir.mktmpdir do |directory|
        calls = "#{directory}/calls"
        File.write("#{directory}/shfmt", <<~SH)
          #!/bin/sh
          echo call >> #{calls}
          exec #{parser} "$@"
        SH
        File.chmod(0o755, "#{directory}/shfmt")
        path = ENV.fetch("PATH")
        ENV["PATH"] = "#{directory}:#{path}"

        parse("printf x; printf y")

        assert_equal 1, File.readlines(calls).length
      ensure
        ENV["PATH"] = path
      end
    end

    private

    def with_alias(name, value)
      Dir.mktmpdir do |directory|
        repository = "#{directory}/repo"
        system("git", "init", "--quiet", repository) or raise "git init failed"
        system("git", "-C", repository, "config", "alias.#{name}", value) or
          raise "git config failed"
        yield directory
      end
    end

    def parser
      ENV
        .fetch("PATH")
        .split(":")
        .map { |directory| "#{directory}/shfmt" }
        .find { |candidate| File.executable?(candidate) }
    end

    def parse(source)
      ShellCommand.parse(source)
    end
  end

  class ProvenStopTest < Minitest::Test
    cover "AgentHooks::ShellCommand.invocation"
    cover "AgentHooks::ShellCommand.mark_proven"
    cover "AgentHooks::ShellCommand.parse"
    cover "AgentHooks::ShellCommand.program"

    def test_empty_source_has_no_commands
      program = ShellCommand.parse("")

      assert_equal [], program.commands
      assert_nil program.error
    end

    {
      "an and list in a group" => ["{ devenv down && echo ok; }", true],
      "the last command in a subshell" => ["(git status; devenv down)", true],
      "the last command in an and list" => ["cd . && devenv down", true],
      "a foreground inline shell" => ["bash -c 'devenv down'", true],
      "a devenv shell" => ["devenv shell -- devenv down", true],
      "a negated command" => ["! devenv down", false],
      "a background command" => ["devenv down &", false],
      "a pipeline" => ["devenv down | tail", false],
      "an or list" => ["devenv down || true", false],
      "a bare redirect after the command" => ["devenv down; >/dev/null", false],
      "a masked inline shell" => ["bash -c 'devenv down' | tail", false],
      "a conditional command" => ["if devenv down; then git status; fi", false]
    }.each do |form, (source, proven)|
      define_method(
        "test_whether_success_proves_a_stop_in_#{form.tr(" ", "_")}"
      ) do
        stop = ShellCommand.parse(source).commands.find(&:stops_services?)

        assert_equal proven, stop.proven
      end
    end
  end
end
