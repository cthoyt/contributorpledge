class GithubWebhooksController < ActionController::API
  def create
    secret = ENV["GITHUB_APP_WEBHOOK_SECRET"].presence
    return head :service_unavailable unless secret && ENV["GITHUB_APP_ID"].present?

    body = request.raw_post
    expected = "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, body)
    return head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(expected, request.headers["X-Hub-Signature-256"].to_s)

    payload = JSON.parse(body)
    return head :bad_request unless payload.is_a?(Hash)
    GithubWebhook.dispatch(request.headers["X-GitHub-Event"], payload)
    head :accepted
  rescue JSON::ParserError, KeyError, TypeError
    head :bad_request
  end
end
