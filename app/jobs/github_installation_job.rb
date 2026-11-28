class GithubInstallationJob < GithubJob
  def perform(installation_id, action, repository_ids = [])
    checks = GithubCheck.where(installation_id: installation_id)
    case action
    when "deleted"
      checks.delete_all
    when "unsuspend"
      checks.find_each { |check| GithubCheckJob.perform_later(check.id) }
    when "removed"
      checks.where(repository_id: repository_ids).distinct.pluck(:repository_id).each do |repository_id|
        # A redelivery can arrive after the repository has been added again.
        checks.where(repository_id: repository_id).delete_all unless GithubApp.installed?(installation_id, repository_id)
      end
    end
  end
end
