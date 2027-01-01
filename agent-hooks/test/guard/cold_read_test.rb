require_relative "../support/guard_helpers"

module AgentHooks
  class ColdReadPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::ColdRead*"
    cover "AgentHooks::Guard::Policies.description_files"
    cover "AgentHooks::Guard::Facts.observe"
    cover "AgentHooks::Guard::Facts.unpresented?"
    cover "AgentHooks::Guard::Facts.real_path"
    cover "AgentHooks::Guard::Facts.prompt"
    cover "AgentHooks::Guard.run"

    def test_description_no_fresh_reader_has_read_is_blocked
      with_description do |description|
        assert_equal cold_read_blocked(description),
                     call("mr-describe 42 #{description}", skills: true)
      end
    end

    def test_description_a_fresh_reader_has_read_is_published
      with_description do |description|
        assert_equal [0, ""],
                     call(
                       "mr-describe 42 #{description}",
                       skills: true,
                       presented: [description]
                     )
      end
    end

    def test_reading_another_file_does_not_count
      with_description do |description|
        assert_equal cold_read_blocked(description),
                     call(
                       "mr-describe 42 #{description}",
                       skills: true,
                       presented: ["#{description}.bak"]
                     )
      end
    end

    def test_an_edit_after_the_read_needs_another_read
      published_after(%w[read Edit skill]) do |result, description|
        assert_equal cold_read_blocked(description), result
      end
    end

    def test_a_shell_edit_after_the_read_needs_another_read
      published_after(%w[read sed skill]) do |result, description|
        assert_equal cold_read_blocked(description), result
      end
    end

    def test_a_read_that_did_not_finish_does_not_count
      with_description do |description|
        with_session do |home, session|
          observe(home, session, "Bash", command: "mr-cold-read #{description}")
          change_writing(home, session)
          merge_request(home, session)
          reply(home, session)

          assert_equal cold_read_blocked(description),
                       call(
                         "mr-describe 42 #{description}",
                         home: home,
                         session_id: session
                       )
        end
      end
    end

    def test_a_read_after_the_latest_edit_is_current
      published_after(%w[read Edit read skill reply]) do |result, _|
        assert_equal [0, ""], result
      end
    end

    def test_an_edit_to_another_file_keeps_the_read
      with_description do |description|
        with_session do |home, session|
          cold_read(home, session, description)
          observe(home, session, "Edit", file_path: "#{description}.bak")
          change_writing(home, session)
          merge_request(home, session)
          reply(home, session)

          assert_equal [0, ""],
                       call(
                         "mr-describe 42 #{description}",
                         home: home,
                         session_id: session
                       )
        end
      end
    end

    def test_a_read_in_a_command_chain_counts
      with_description do |description|
        with_session do |home, session|
          record_read(home, description)
          observe(
            home,
            session,
            "Bash",
            command: "printf start && mr-cold-read #{description} | tee out"
          )
          change_writing(home, session)
          merge_request(home, session)
          reply(home, session)

          assert_equal [0, ""],
                       call(
                         "mr-describe 42 #{description}",
                         home: home,
                         session_id: session
                       )
        end
      end
    end

    def test_a_relative_read_resolves_against_its_working_directory
      with_description do |description|
        with_session do |home, session|
          cold_read(
            home,
            session,
            File.basename(description),
            cwd: File.dirname(description)
          )
          change_writing(home, session)
          merge_request(home, session)
          publish = -> do
            call(
              "mr-describe 42 #{description}",
              home: home,
              session_id: session
            )
          end

          assert_equal unpresented_blocked(description), publish.call
          reply(home, session)
          assert_equal [0, ""], publish.call
        end
      end
    end

    def test_an_unread_description_published_after_cd_is_blocked
      with_description do |description|
        drafts = File.dirname(description)

        assert_equal cold_read_blocked(description),
                     call(
                       "cd #{File.basename(drafts)} && mr-describe 42 mr-description.md",
                       cwd: File.dirname(drafts),
                       skills: true
                     )
      end
    end

    {
      "pi_which_reports_the_directory_before_cd" => "..",
      "claude_code_which_reports_the_directory_after_cd" => "."
    }.each do |host, reported|
      define_method("test_an_unanswered_read_after_cd_counts_in_#{host}") do
        with_description do |description|
          drafts = File.dirname(description)
          with_session do |home, session|
            change_writing(home, session)
            merge_request(home, session)
            cold_read(
              home,
              session,
              description,
              cwd: File.expand_path(reported, drafts),
              tool_input: {
                "command" =>
                  "cd #{File.basename(drafts)} && mr-cold-read mr-description.md"
              }
            )

            assert_equal unpresented_blocked(description),
                         call(
                           "mr-describe 42 #{description}",
                           home: home,
                           session_id: session
                         )
          end
        end
      end
    end

    def test_a_read_the_user_has_not_answered_blocks_publishing
      published_after(%w[skill read]) do |result, description|
        assert_equal unpresented_blocked(description), result
      end
    end

    def test_a_reply_before_the_read_does_not_cover_it
      published_after(%w[skill reply read]) do |result, description|
        assert_equal unpresented_blocked(description), result
      end
    end

    {
      "a_linked_path_counts_for_the_real_one" => %w[linked real],
      "the_real_path_counts_for_a_linked_one" => %w[real linked]
    }.each do |name, (read, published)|
      define_method("test_an_unanswered_read_through_#{name}") do
        with_description do |description|
          with_session do |home, session|
            File.symlink(File.dirname(description), "#{home}/linked")
            paths = {
              "real" => description,
              "linked" => "#{home}/linked/mr-description.md"
            }
            change_writing(home, session)
            merge_request(home, session)
            cold_read(home, session, paths.fetch(read))

            assert_equal unpresented_blocked(paths.fetch(published)),
                         call(
                           "mr-describe 42 #{paths.fetch(published)}",
                           home: home,
                           session_id: session
                         )
          end
        end
      end
    end

    def test_feedback_does_not_authorize_publication
      published_after(%w[skill read feedback]) do |result, description|
        assert_equal unpresented_blocked(description), result
      end
    end

    def test_a_title_only_publication_still_needs_exact_go
      with_session do |home, session|
        change_writing(home, session)
        merge_request(home, session)
        prompt(home, session, "go ahead")
        status, message =
          call("gh pr create --title Ready", home: home, session_id: session)
        assert_equal 2, status
        assert_includes message, "exact 'go'"
      end
    end

    def test_one_go_allows_only_one_publication
      with_description do |description|
        with_session do |home, session|
          change_writing(home, session)
          merge_request(home, session)
          cold_read(home, session, description)
          prompt(home, session, "go")
          command = "gh pr edit 42 --body-file #{description}"
          assert_equal [0, ""], call(command, home: home, session_id: session)
          observe(home, session, "Bash", command: command)

          assert_equal needs_go(command, "publishes an MR or PR."),
                       call(command, home: home, session_id: session)
        end
      end
    end

    def test_exact_go_after_the_read_allows_publishing
      published_after(%w[skill read reply]) do |result, _|
        assert_equal [0, ""], result
      end
    end

    def test_a_read_after_a_reply_and_an_edit_needs_another_reply
      published_after(%w[read reply Edit read skill]) do |result, description|
        assert_equal unpresented_blocked(description), result
      end
    end

    def test_only_the_description_awaiting_a_reply_is_named
      with_description do |first|
        with_description do |second|
          with_session do |home, session|
            change_writing(home, session)
            merge_request(home, session)
            cold_read(home, session, first)
            reply(home, session)
            cold_read(home, session, second)

            assert_equal unpresented_blocked(second),
                         call(
                           "mr-describe 42 #{first} && mr-describe 43 #{second}",
                           home: home,
                           session_id: session
                         )
          end
        end
      end
    end

    def test_every_description_awaiting_a_reply_is_named
      with_description do |first|
        with_description do |second|
          with_session do |home, session|
            change_writing(home, session)
            merge_request(home, session)
            cold_read(home, session, first)
            cold_read(home, session, second)

            assert_equal unpresented_blocked(first, second),
                         call(
                           "mr-describe 42 #{first} && mr-describe 43 #{second}",
                           home: home,
                           session_id: session
                         )
          end
        end
      end
    end

    def test_an_unanswered_read_of_another_file_does_not_block
      with_description do |description|
        with_session do |home, session|
          change_writing(home, session)
          merge_request(home, session)
          cold_read(home, session, description)
          reply(home, session)
          cold_read(home, session, "#{description}.bak")

          assert_equal [0, ""],
                       call(
                         "mr-describe 42 #{description}",
                         home: home,
                         session_id: session
                       )
        end
      end
    end

    def test_a_read_without_a_file_records_nothing
      with_description do |description|
        with_session do |home, session|
          observe(home, session, "Bash", command: "mr-cold-read")
          change_writing(home, session)
          merge_request(home, session)

          assert_equal cold_read_blocked(description),
                       call(
                         "mr-describe 42 #{description}",
                         home: home,
                         session_id: session
                       )
        end
      end
    end

    def test_every_unread_description_is_named
      with_description do |first|
        with_description do |second|
          command = "mr-describe 42 #{first} && mr-describe 43 #{second}"

          assert_equal cold_read_blocked(first, second),
                       call(command, skills: true)
        end
      end
    end

    def test_only_the_unread_description_is_named
      with_description do |first|
        with_description do |second|
          command = "mr-describe 42 #{first} && mr-describe 43 #{second}"

          assert_equal cold_read_blocked(second),
                       call(command, skills: true, presented: [first])
        end
      end
    end

    def test_two_publications_need_separate_approvals
      with_description do |first|
        with_description do |second|
          command = "mr-describe 42 #{first} && mr-describe 43 #{second}"

          status, message =
            call(command, skills: true, presented: [first, second])
          assert_equal 2, status
          assert_includes message, "approve each separately"
        end
      end
    end

    def test_a_commit_before_an_unread_description_does_not_hide_it
      with_description do |description|
        with_commit_message("Document hook policy\n") do |message|
          command = "git commit -F #{message} && mr-describe 42 #{description}"

          assert_equal cold_read_blocked(description),
                       call(command, skills: true)
        end
      end
    end

    def test_description_file_of_a_creating_script_needs_a_read
      with_description do |description|
        script = "#{File.dirname(description)}/open.sh"
        File.write(
          script,
          "glab mr create --squash-before-merge=false --description-file #{description}\n"
        )

        assert_equal cold_read_blocked(description), call(script, skills: true)
      end
    end

    def test_pr_body_file_needs_a_read
      with_description do |description|
        command = "gh pr edit 42 --body-file #{description}"

        assert_equal cold_read_blocked(description), call(command, skills: true)
        assert_equal [0, ""],
                     call(command, skills: true, presented: [description])
      end
    end

    def test_commit_message_needs_no_read
      with_commit_message("Document hook policy\n") do |path|
        assert_equal [0, ""], call("git commit -F #{path}", skills: true)
      end
    end

    def test_missing_description_needs_no_read
      assert_equal [0, ""],
                   call(
                     "mr-describe 42 /tmp/missing.md",
                     skills: true,
                     approved: true
                   )
    end

    private

    def with_description
      Dir.mktmpdir do |directory|
        description = "#{File.realpath(directory)}/mr-description.md"
        File.write(description, "The importer stops at the first bad row.\n")
        yield description
      end
    end

    def published_after(steps)
      with_description do |description|
        with_session do |home, session|
          merge_request(home, session)
          steps.each do |step|
            case step
            when "read"
              cold_read(home, session, description)
            when "skill"
              change_writing(home, session)
            when "feedback"
              prompt(home, session, "publish it")
            when "reply"
              reply(home, session)
            when "sed"
              File.write(description, "The importer skips bad rows.\n")
            else
              File.write(description, "The importer skips bad rows.\n")
              observe(home, session, step, file_path: description)
            end
          end

          yield(
            call(
              "mr-describe 42 #{description}",
              home: home,
              session_id: session
            ),
            description
          )
        end
      end
    end
  end
end
