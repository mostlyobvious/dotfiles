require_relative "../support/guard_helpers"

module AgentHooks
  class ShellEditPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::ShellEdit*"

    def test_sed_short_in_place_option_is_blocked
      assert_equal shell_edit_blocked("sed -i '' 's/old/new/' file"),
                   call("sed -i '' 's/old/new/' file")
    end

    def test_sed_long_in_place_option_is_blocked
      command = "sed --in-place=.bak 's/old/new/' file"

      assert_equal shell_edit_blocked(command), call(command)
    end

    def test_sed_long_in_place_flag_is_blocked
      command = "sed --in-place 's/old/new/' file"

      assert_equal shell_edit_blocked(command), call(command)
    end

    def test_sed_in_place_after_another_command_is_blocked
      command = "printf ready && sed -i.bak 's/old/new/' file"

      assert_equal shell_edit_blocked(command), call(command)
    end

    {
      "quiet" => "sed -ni '' 's/old/new/p' file",
      "extended" => "sed -Ei.bak 's/(old)/new/' file"
    }.each do |name, command|
      define_method("test_sed_#{name}_in_place_flags_are_blocked") do
        assert_equal shell_edit_blocked(command), call(command)
      end
    end

    def test_sed_in_place_inside_a_script_is_blocked
      Dir.mktmpdir do |directory|
        File.write("#{directory}/edit.sh", "sed -i '' s/old/new/ file\n")

        assert_equal shell_edit_blocked("sh edit.sh"),
                     call("sh edit.sh", cwd: directory)
      end
    end

    def test_perl_in_place_option_is_blocked
      command = "perl -pi -e 's/old/new/' file"

      assert_equal shell_edit_blocked(command), call(command)
    end

    def test_perl_bare_in_place_option_is_blocked
      command = "perl -i -e 's/old/new/' file"

      assert_equal shell_edit_blocked(command), call(command)
    end

    def test_perl_combined_in_place_option_is_blocked
      command = "perl -0777pi -e 's/old/new/' file"

      assert_equal shell_edit_blocked(command), call(command)
    end

    {
      "a backup suffix" => "perl -pi.bak -e 's/old/new/' file",
      "a separate backup option" => "perl -i.orig -pe 's/old/new/' file"
    }.each do |form, command|
      define_method("test_perl_in_place_edit_with_#{form}_is_blocked") do
        assert_equal shell_edit_blocked(command), call(command)
      end
    end

    {
      "a module" => "perl -Mstrict -e 'print 1'",
      "a library directory" => "perl -Ilib report.pl",
      "an attached program" => "perl -ne'print if /x/' file"
    }.each do |form, command|
      define_method("test_perl_option_with_#{form}_is_not_an_edit") do
        assert_equal [0, ""], call(command)
      end
    end

    {
      "a scratch file" =>
        "sed -i.bak '1s/.*/Subject/' /private/tmp/claude/scratchpad/message",
      "perl with a backup of a scratch file" =>
        "perl -pi.bak -e 's/old/new/' /tmp/notes.txt",
      "a scratch file with an empty suffix" =>
        "sed -i '' 's/old/new/' /tmp/notes.txt",
      "several scratch files" => "sed -i.bak s/old/new/ /tmp/a.txt /tmp/b.txt",
      "perl on a scratch file" => "perl -pi -e 's/old/new/' /tmp/notes.txt",
      "a scratch file with two scripts" =>
        "sed -i.bak -e s/old/new/ -e s/a/b/ /tmp/notes.txt",
      "a scratch file with a script file" =>
        "sed -i.bak --file edit.sed /tmp/notes.txt",
      "a scratch file with a long script option" =>
        "sed -i.bak --expression s/old/new/ /tmp/notes.txt"
    }.each do |name, command|
      define_method("test_in_place_edit_of_#{name.tr(" ", "_")}_is_allowed") do
        assert_equal [0, ""], call(command)
      end
    end

    {
      "a scratch file and a repository file" =>
        "sed -i.bak s/old/new/ /tmp/a.txt lib/b.rb",
      "a script that only looks like a scratch path" =>
        "sed -i.bak /tmp/d lib/b.rb",
      "no file" => "sed -i.bak /tmp/d",
      "a repository file before a scratch file with an attached script" =>
        "sed -i.bak --expression=s/old/new/ lib/b.rb /tmp/a.txt",
      "a repository file before a scratch file with a short attached script" =>
        "sed -i.bak -es/old/new/ lib/b.rb /tmp/a.txt",
      "a repository file after a script that looks like a scratch path" =>
        "sed -i.bak -e /tmp/d lib/b.rb",
      "a repository file after a script file under the scratch directory" =>
        "sed -i.bak -f /tmp/edit.sed lib/b.rb",
      "a repository file named before the options" =>
        "sed lib/b.rb -i.bak -e s/old/new/ /tmp/a.txt",
      "a script alone after its option" => "sed -i.bak -e /tmp/d",
      "a path that climbs out of the scratch directory" =>
        "sed -i.bak s/old/new/ /tmp/../etc/hosts",
      "a scratch path built from a variable" =>
        "sed -i.bak s/old/new/ /tmp/$NAME/a.txt",
      "a directory that only starts like the scratch one" =>
        "sed -i.bak s/old/new/ /tmpfiles/a.txt"
    }.each do |name, command|
      define_method("test_in_place_edit_of_#{name.tr(" ", "_")}_is_blocked") do
        assert_equal shell_edit_blocked(command), call(command)
      end
    end

    {
      "a document rewrite with a heredoc" =>
        "cat > wyniki.md <<'END'\n# Results\nEND",
      "a document append in an inline shell" =>
        "bash -c 'echo result >> wyniki.md'",
      "a group that sends both streams to a file" =>
        "{ echo result; } &> results.log",
      "a file opened by a redirect alone" => "> wyniki.md",
      "a path built from a variable" => 'echo result > "$output"',
      "a path outside the scratch directory" =>
        "echo result > /tmp/../etc/hosts"
    }.each do |example, command|
      define_method("test_redirecting_to_#{example.tr(" ", "_")}_is_blocked") do
        status, message = call(command)

        assert_equal 2, status
        assert_includes message, "redirects shell output to a file"
      end
    end

    {
      "a scratch file" =>
        "cat > /private/tmp/diagram.txt <<'END'\nworkflow\nEND",
      "the null device and an open descriptor" => "report > /dev/null 2>&1",
      "a process" => "report > >(wc -l)",
      "read-only input" => "wc -l < wyniki.md",
      "a quoted redirect example" => "printf '%s' 'cat > wyniki.md'",
      "a repository generator without a redirect" => "./scripts/generate-report"
    }.each do |example, command|
      define_method("test_allowing_#{example.tr(" -", "_")}") do
        assert_equal [0, ""], call(command)
      end
    end

    def test_redirect_to_a_document_inside_a_shell_script_is_blocked
      Dir.mktmpdir do |directory|
        File.write("#{directory}/report.sh", "printf result > wyniki.md\n")

        status, message = call("sh report.sh", cwd: directory)

        assert_equal 2, status
        assert_includes message, "redirects shell output to a file"
      end
    end

    def test_sed_that_writes_to_stdout_is_allowed
      assert_equal [0, ""], call("sed 's/old/new/' file")
    end

    def test_similar_command_name_is_allowed
      assert_equal [0, ""], call("sediment -i file")
    end

    def test_perl_without_in_place_option_is_allowed
      assert_equal [0, ""], call("perl -pe 's/old/new/' file")
    end
  end
end
