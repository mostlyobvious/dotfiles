require "json"
require "uri"

module AgentHooks
  module Worktree
    module MergeRequest
      def self.lookup(entries, env)
        pending =
          entries.filter_map do |entry|
            origin =
              GitRepository.read(entry.main, %w[remote get-url origin], env)
            remote =
              origin&.match(
                %r{\A(?:https://|(?:ssh://)?git@)(github\.com|gitlab\.com)[:/](.+)\z}
              )
            unless remote
              entry.state = "unknown-host"
              next
            end
            [entry, remote[1], remote[2].delete_suffix(".git")]
          end
        2.times do
          query(pending, "open", env)
          query(pending.select { |entry,| entry.state == "none" }, "all", env)
          pending.select! { |entry,| entry.state == "error" }
          break if pending.empty?
        end
      end

      def self.query(batch, filter, env)
        jobs =
          batch.map do |entry, host, project|
            command = request(host, project, entry.branch, filter)
            [entry, start(command, env)]
          end
        jobs.each do |entry, job|
          entry.number, entry.state = result(job, filter) || %w[- error]
        end
      end

      def self.start(command, env)
        reader, writer = IO.pipe
        pid = spawn(env, *command, out: writer, err: File::NULL, in: File::NULL)
        [reader, pid]
      rescue Errno::ENOENT
        reader.close
        nil
      ensure
        writer&.close
      end

      def self.request(host, project, branch, filter)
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
      end

      def self.result(job, filter)
        return unless job
        reader, pid = job
        output = reader.read
        reader.close
        _, status = Process.wait2(pid)
        return unless status.success?
        reviews = JSON.parse(output)
        return unless reviews.is_a?(Array)
        return %w[- none] if reviews.empty?
        review = reviews.first
        return unless review.is_a?(Hash)
        number = review["iid"] || review["number"]
        state = review["state"].to_s.downcase
        unless number.is_a?(Integer) &&
                 %w[opened open merged closed].include?(state)
          return
        end
        return if filter == "open" && !%w[opened open].include?(state)
        [number, state == "open" ? "opened" : state]
      rescue JSON::ParserError
        nil
      end

      def self.encode(value)
        URI.encode_www_form_component(value).gsub("+", "%20")
      end

      private_class_method :query, :start, :request, :result, :encode
    end
    private_constant :MergeRequest
  end
end
