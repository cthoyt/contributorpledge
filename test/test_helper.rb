ENV["RAILS_ENV"] ||= "test"
ENV["GITHUB_CLIENT_ID"] = "test-client"
ENV["GITHUB_CLIENT_SECRET"] = "test-secret"
ENV["ORCID_CLIENT_ID"] = "test-orcid-client"
ENV["ORCID_CLIENT_SECRET"] = "test-orcid-secret"
ENV.delete("ORCID_HOST")
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class ActionDispatch::IntegrationTest
  def github_login(uid, username, params: {})
    stub_request(:post, "https://github.com/login/oauth/access_token")
      .to_return(headers: { "Content-Type" => "application/json" }, body: { access_token: "test-token" }.to_json)
    stub_request(:get, "https://api.github.com/user")
      .to_return(headers: { "Content-Type" => "application/json" }, body: { id: uid, login: username }.to_json)
    oauth_round_trip("github", "github.com", params)
  end

  def orcid_login(id, params: {})
    stub_request(:post, "https://orcid.org/oauth/token")
      .with(body: hash_including("client_id" => "test-orcid-client", "client_secret" => "test-orcid-secret"))
      .to_return(headers: { "Content-Type" => "application/json" },
                 body: { access_token: "test-token", token_type: "bearer", scope: "/authenticate", name: "Sofia Garcia", orcid: id }.to_json)
    query = oauth_round_trip("orcid", "orcid.org", params)
    assert_equal "/authenticate", query.fetch("scope")
  end

  def oauth_round_trip(provider, host, params)
    post "/auth/#{provider}", params: params
    assert_response :redirect
    location = URI(response.location)
    assert_equal host, location.host
    query = Rack::Utils.parse_query(location.query)
    get "/auth/#{provider}/callback", params: { state: query.fetch("state"), code: "test-code" }
    query
  end
end
