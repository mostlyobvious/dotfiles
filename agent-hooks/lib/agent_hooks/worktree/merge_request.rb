require "json"
require "uri"

module AgentHooks
  module Worktree
    module MergeRequest
      def self.lookup(main, branch, env)
        origin = GitRepository.read(main, %w[remote get-url origin], env)
        remote =
          origin&.match(
            %r{\A(?:https://|(?:ssh://)?git@)(github\.com|gitlab\.com)[:/](.+)\z}
          )
        return "-", "unknown-host" unless remote

        project = remote[2].delete_suffix(".git")
        2.times do
          result = find(remote[1], project, branch, env)
          return result if result
        end
        %w[- error]
      end

      def self.find(host, project, branch, env)
        %w[open all].each do |filter|
          command =
            if host == "github.com"
              [
                "gh",
                "pr",
                "list",
                "-R",
                project,
                "--head",
                branch,
                "--state",
                filter,
                "--limit",
                "1",
                "--json",
                "number,state"
              ]
            else
              state = filter == "open" ? "opened" : "all"
              [
                "glab",
                "api",
                "projects/#{encode(project)}/merge_requests?source_branch=#{encode(branch)}&state=#{state}&per_page=1"
              ]
            end
          output, _, status = Open3.capture3(env, *command)
          return unless status.success?
          reviews = JSON.parse(output)
          return unless reviews.is_a?(Array)
          next if reviews.empty?
          review = reviews.first
          return unless review.is_a?(Hash)
          number = review["iid"] || review["number"]
          state = review["state"].to_s.downcase
          unless number.is_a?(Integer) &&
                   %w[opened open merged closed].include?(state)
            return
          end
          return if filter == "open" && !%w[opened open].include?(state)
          return number, state == "open" ? "opened" : state
        end
        %w[- none]
      rescue JSON::ParserError, Errno::ENOENT
        nil
      end

      def self.encode(value)
        URI.encode_www_form_component(value).gsub("+", "%20")
      end

      private_class_method :find, :encode
    end
    private_constant :MergeRequest
  end
end
