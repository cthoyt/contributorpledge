class GithubCheck < ApplicationRecord
  NAME = "Contributor Pledge"

  def self.refresh_for_authors(author_ids)
    where(author_id: author_ids).find_each do |check|
      GithubCheckJob.perform_later(check.id)
    end
  end

  def refresh!(rerun: false, event_installation_id: nil, requested_run: nil)
    with_lock do
      current_installation = event_installation_id || installation_id
      api = GithubApp.new(current_installation, repository_id)
      pull = api.pull(pull_number)
      unless pull && pull.state == "open" && pull.base.repo.id == repository_id
        return destroy!
      end
      sha = pull.head.sha
      self.author_id = pull.user.id
      bot = pull.user.type == "Bot"
      unless bot
        identity = Identity.verified.find_by(host: "github.com", external_id: author_id.to_s)
        signature = identity&.user&.active_signature
      end
      return if !rerun && current_installation == installation_id && run_id && head_sha == sha && signature_public_id == signature&.public_id

      external_id = "pledge:#{repository_id}:#{pull_number}"
      previous = run_id if head_sha == sha
      previous ||= requested_run["id"] if requested_run && requested_run["head_sha"] == sha
      previous ||= api.find_run(sha, external_id)
      published = api.publish(sha, external_id, previous, result(signature, bot: bot))
      update!(installation_id: current_installation, head_sha: sha, run_id: published, signature_public_id: signature&.public_id)
    rescue GithubApp::RepositoryUnavailable
      destroy! if current_installation == installation_id
    end
  end

  def result(signature, bot:)
    if bot
      return { status: "completed", conclusion: "success",
               output: { title: "Pledge not required", summary: "Bot-authored pull request — pledge not required." } }
    end

    routes = Rails.application.routes.url_helpers
    options = Rails.application.config.action_mailer.default_url_options
    if signature
      url = routes.signatory_url(signature, **options)
      title = "The pull request author has signed the pledge"
      summary = "[View the public signature](#{url})."
    else
      url = routes.root_url(**options, anchor: "guidelines")
      title = "No active signature for this GitHub account"
      summary = "[Read and sign the pledge](#{url}) with the GitHub account that opened this pull request."
    end
    { status: "completed", conclusion: signature ? "success" : "failure", details_url: url,
      output: { title: title, summary: summary } }
  end
end
