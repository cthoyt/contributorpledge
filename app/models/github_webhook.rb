class GithubWebhook
  def self.dispatch(event, payload)
    action = payload["action"]
    case event
    when "pull_request"
      return unless %w[opened reopened synchronize edited closed].include?(action)
      author = payload.fetch("pull_request").fetch("user")
      return if author.fetch("type") == "Bot"
      pull = { "installation_id" => payload.fetch("installation").fetch("id"),
               "repository_id" => payload.fetch("repository").fetch("id"),
               "pull_number" => payload.fetch("number"), "author_id" => author.fetch("id") }
      GithubCheckJob.perform_later(pull: pull)
    when "check_run", "check_suite"
      return unless action == "rerequested"
      entity = payload.fetch(event)
      return unless entity.fetch("app").fetch("id").to_s == ENV.fetch("GITHUB_APP_ID")
      installation_id = payload.fetch("installation").fetch("id")
      repository_id = payload.fetch("repository").fetch("id")
      checks = GithubCheck.where(repository_id: repository_id)
      if event == "check_run"
        return unless entity.fetch("name") == GithubCheck::NAME
        if entity["external_id"].present?
          number = entity["external_id"][/\Apledge:#{repository_id}:([1-9]\d*)\z/, 1]
          return unless number
          pull = { "installation_id" => installation_id, "repository_id" => repository_id, "pull_number" => number.to_i }
          return GithubCheckJob.perform_later(pull: pull, rerun: true, requested_run: entity.slice("id", "head_sha"))
        end
        checks = checks.where(run_id: entity.fetch("id"))
      else
        checks = checks.where(head_sha: entity.fetch("head_sha"))
      end
      checks.find_each { |check| GithubCheckJob.perform_later(check.id, rerun: true, installation_id: installation_id) }
    when "installation"
      if %w[deleted unsuspend].include?(action)
        GithubInstallationJob.perform_later(payload.fetch("installation").fetch("id"), action)
      end
    when "installation_repositories"
      if action == "removed"
        GithubInstallationJob.perform_later(payload.fetch("installation").fetch("id"), action,
                                           payload.fetch("repositories_removed").pluck("id"))
      end
    end
  end
end
