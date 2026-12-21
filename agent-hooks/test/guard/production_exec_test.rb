require_relative "../support/guard_helpers"

module AgentHooks
  class ProductionExecPolicyTest < Minitest::Test
    include GuardHelpers
    cover "AgentHooks::Guard::Policies::ProductionExec*"

    {
      "rails runner" =>
        "kubectl --context production -n production exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "bundled rails runner" =>
        "kubectl --context production -n production exec deploy/backend-web -- bundle exec rails runner 'puts 1'",
      "rails console" =>
        "kubectl --context production -n production exec -it deploy/backend-web -- bin/rails console",
      "rake task" =>
        "kubectl --context production -n production exec deploy/backend-web -- bundle exec rake stats",
      "plain ruby" =>
        "kubectl --context production -n production exec deploy/backend-web -- ruby -e 'puts 1'",
      "irb" =>
        "kubectl --context production -n production exec -it deploy/backend-web -- irb",
      "the US cluster" =>
        "kubectl --context production-us -n production exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "an inline context" =>
        "kubectl --context=production -n production exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "a context after exec" =>
        "kubectl exec --context production deploy/backend-web -- bin/rails runner 'puts 1'",
      "the current context" =>
        "kubectl -n production exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "a script piped to the runner" =>
        "kubectl --context production -n production exec -i deploy/backend-web -- bin/rails runner - < check.rb",
      "a runner inside a pod shell" =>
        "kubectl --context production -n production exec -i deploy/backend-web -- sh -c 'cat > /tmp/plan.rb; bundle exec rails runner /tmp/plan.rb'",
      "a context from a loop variable" =>
        "for ctx in production-us production; do kubectl --context $ctx -n production exec deploy/backend-web -- bin/rails runner 'puts 1'; done",
      "a context from a substitution" =>
        "kubectl --context $(cat context) -n production exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "a context flag without a name" =>
        "kubectl exec deploy/backend-web -- bin/rails console --context",
      "a later command in a chain" =>
        "kubectl --context production get pods; kubectl --context production -n production exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "kubectl by path" =>
        "/usr/local/bin/kubectl --context production exec deploy/backend-web -- bin/rails runner 'puts 1'"
    }.each do |name, command|
      define_method("test_#{name.tr(" -", "__")}_is_blocked") do
        assert_equal [2, PRODUCTION_EXEC_MESSAGE], call(command)
      end
    end

    {
      "a staging runner" =>
        "kubectl --context staging -n staging-02 exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "an inline staging context" =>
        "kubectl --context=staging -n staging-02 exec deploy/backend-web -- bin/rails runner 'puts 1'",
      "a production read" =>
        "kubectl --context production -n production get pods",
      "a production exec without Ruby" =>
        "kubectl --context production -n production exec deploy/backend-web -- cat config/puma.rb",
      "a Ruby file read in production" =>
        "kubectl --context production -n production exec deploy/backend-web -- cat lib/ruby.rb",
      "a local runner" => "bin/rails runner 'puts 1'",
      "an assignment alone" => "CONTEXT=production",
      "a runner named before exec" =>
        "kubectl --context production -n rails exec deploy/backend-web -- ls",
      "another tool's exec" =>
        "docker --context production exec web bin/rails runner 'puts 1'"
    }.each do |name, command|
      define_method("test_#{name.tr(" -'", "___")}_is_allowed") do
        assert_equal [0, ""], call(command)
      end
    end
  end
end
