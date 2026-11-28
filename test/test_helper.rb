ENV["RAILS_ENV"] ||= "test"
ENV["GITHUB_CLIENT_ID"] = "test-client"
ENV["GITHUB_CLIENT_SECRET"] = "test-secret"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class ActionDispatch::IntegrationTest
  def github_login(uid, username, params: {})
    stub_request(:post, "https://github.com/login/oauth/access_token")
      .to_return(headers: { "Content-Type" => "application/json" }, body: { access_token: "test-token" }.to_json)
    stub_request(:get, "https://api.github.com/user")
      .to_return(headers: { "Content-Type" => "application/json" }, body: { id: uid, login: username }.to_json)
    post "/auth/github", params: params
    assert_response :redirect
    location = URI(response.location)
    assert_equal "github.com", location.host
    state = Rack::Utils.parse_query(location.query).fetch("state")
    get "/auth/github/callback", params: { state: state, code: "test-code" }
  end
end
