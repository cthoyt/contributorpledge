class GithubCheckJob < GithubJob
  retry_on ActiveRecord::RecordNotFound, wait: 1.second, attempts: 3
  discard_on GithubApp::RepositoryUnavailable

  def perform(id = nil, pull: nil, rerun: false, installation_id: nil, requested_run: nil)
    if pull
      installation_id = pull.fetch("installation_id")
      check = GithubCheck.find_or_create_by!(pull.slice("repository_id", "pull_number")) do |row|
        row.installation_id = installation_id
        row.author_id = pull["author_id"] || GithubApp.new(installation_id, row.repository_id).pull(row.pull_number)&.user&.id
        return unless row.author_id
      end
    else
      check = GithubCheck.find_by(id: id)
    end
    check&.refresh!(rerun: rerun, event_installation_id: installation_id, requested_run: requested_run)
  end
end
