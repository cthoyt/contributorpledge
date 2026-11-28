class GithubJob < ActiveJob::Base
  retry_on Octokit::ServerError, Octokit::TooManyRequests, Octokit::AbuseDetected,
           Faraday::ConnectionFailed, Faraday::TimeoutError, wait: :polynomially_longer, attempts: 8
  discard_on Octokit::InstallationSuspended
end
