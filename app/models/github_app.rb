class GithubApp
  class RepositoryUnavailable < StandardError; end

  def self.install_url
    slug = ENV["GITHUB_APP_SLUG"].presence
    "https://github.com/apps/#{slug}/installations/new" if slug
  end

  def self.client(token)
    Octokit::Client.new(bearer_token: token, auto_paginate: true,
                        connection_options: { request: { open_timeout: 3, timeout: 8 } })
  end

  def self.app_client
    now = Time.current.to_i
    key = OpenSSL::PKey::RSA.new(ENV.fetch("GITHUB_APP_PRIVATE_KEY").gsub('\\n', "\n"))
    jwt = JWT.encode({ iss: ENV.fetch("GITHUB_APP_ID"), iat: now - 60, exp: now + 540 }, key, "RS256")
    client(jwt)
  end

  def self.installed?(installation_id, repository_id)
    app_client.find_repository_installation(repository_id).id == installation_id
  rescue Octokit::NotFound
    false
  end

  def initialize(installation_id, repository_id)
    @repository_id = repository_id
    grant = GithubApp.app_client.create_app_installation_access_token(
      installation_id, repository_ids: [repository_id], permissions: { pull_requests: "read", checks: "write" }
    )
    @client = GithubApp.client(grant.token)
  rescue Octokit::NotFound
    raise RepositoryUnavailable
  rescue Octokit::UnprocessableEntity
    raise if GithubApp.installed?(installation_id, repository_id)
    raise RepositoryUnavailable
  end

  def pull(number)
    @client.pull_request(@repository_id, number)
  rescue Octokit::NotFound
    nil
  end

  def find_run(sha, external_id)
    runs = @client.check_runs_for_ref(@repository_id, sha, check_name: GithubCheck::NAME,
                                      app_id: ENV.fetch("GITHUB_APP_ID"), filter: "all")
    runs.check_runs.find { |run| run.external_id == external_id }&.id
  rescue Octokit::NotFound
    nil
  end

  def publish(sha, external_id, run_id, result)
    if run_id
      begin
        @client.update_check_run(@repository_id, run_id, result)
        return run_id
      rescue Octokit::NotFound
        # GitHub can expire an old check run while its pull request is still open.
      end
    end
    @client.create_check_run(@repository_id, GithubCheck::NAME, sha, result.merge(external_id: external_id)).id
  end
end
