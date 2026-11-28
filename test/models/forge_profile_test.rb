require "test_helper"
require "webmock/minitest"

class ForgeProfileTest < ActiveSupport::TestCase
  test "reads current account IDs and public challenge fields from each forge" do
    examples = [
      ["gitlab.com", "https://gitlab.com/api/v4/users?username=aLiCe", [{ id: 42, username: "Alice", name: "pledge-token" }], "display name"],
      ["codeberg.org", "https://codeberg.org/api/v1/users/aLiCe", { id: 42, login: "Alice", description: "pledge-token" }, "bio"],
      ["gitea.com", "https://gitea.com/api/v1/users/aLiCe", { id: 42, login: "Alice", description: "pledge-token" }, "bio"]
    ]
    examples.each do |host, api, body, field|
      stub_request(:get, api).to_return(body: body.to_json)
      profile = ForgeProfile.parse(" https://#{host.upcase}/aLiCe/ ").fetch
      assert_equal [host, "Alice", "42", field, "pledge-token"],
        [profile.host, profile.username, profile.external_id, profile.challenge_field, profile.challenge_text]
      assert_equal "https://#{host}/Alice", profile.url
    end
  end

  test "rejects unsupported addresses and paths before any request" do
    [
      "https://unknown.example/alice", "http://github.com/alice", "https://github.com:9999/alice",
      "https://user@github.com/alice", "https://github.com/alice/project", "https://github.com/..",
      "https://github.com/alice%2Fproject", "https://github.com/alice?a=b", "https://github.com/alice#fragment",
      "https://github.com/", "alice", nil
    ].each do |input|
      assert_raises(ForgeProfile::InvalidURL) { ForgeProfile.parse(input) }
    end
  end

  test "github.com verifies via sign-in only" do
    assert_raises(ForgeProfile::InvalidURL) { ForgeProfile.parse("https://github.com/alice").fetch }
  end

  test "exact GitLab search must contain the requested account" do
    stub_request(:get, "https://gitlab.com/api/v4/users?username=alice")
      .to_return(body: [{ id: 13, username: "alice2", name: "pledge-token" }].to_json)
    assert_raises(ForgeProfile::NotFound) { ForgeProfile.parse("https://gitlab.com/alice").fetch }
  end

  test "the overall request deadline bounds a slow response" do
    stub_request(:get, "https://gitea.com/api/v1/users/alice").to_return do
      sleep 1
      { body: { id: 1, login: "alice" }.to_json }
    end
    stub_const(ForgeProfile, :REQUEST_TIMEOUT, 0.02) do
      assert_raises(ForgeProfile::Unavailable) { ForgeProfile.parse("https://gitea.com/alice").fetch }
    end
  end

  test "a missing profile is distinct from a forge error" do
    profile = ForgeProfile.parse("https://gitea.com/alice")
    endpoint = stub_request(:get, "https://gitea.com/api/v1/users/alice")
    endpoint.to_return(status: 404)
    assert_raises(ForgeProfile::NotFound) { profile.fetch }
    endpoint.to_return(status: 429)
    assert_raises(ForgeProfile::Unavailable) { profile.fetch }
    endpoint.to_timeout
    assert_raises(ForgeProfile::Unavailable) { profile.fetch }
  end

  test "rejects redirects, malformed responses and mismatched accounts" do
    profile = ForgeProfile.parse("https://codeberg.org/alice")
    endpoint = stub_request(:get, "https://codeberg.org/api/v1/users/alice")
    endpoint.to_return(status: 302, headers: { "Location" => "https://unconfigured.example/users/alice" })
    assert_raises(ForgeProfile::Unavailable) { profile.fetch }
    ["<html>", "[]", { login: "alice" }.to_json, { id: 42, login: "other" }.to_json].each do |body|
      endpoint.to_return(body: body)
      assert_raises(ForgeProfile::Unavailable) { profile.fetch }
    end
  end

  test "uses the selected adapter for a configured forge instance" do
    previous = ENV["FORGE_HOSTS"]
    ENV["FORGE_HOSTS"] = "git.example.org=forgejo"
    stub_request(:get, "https://git.example.org/api/v1/users/alice")
      .to_return(body: { id: 5, login: "alice", description: "test" }.to_json)
    assert_equal "5", ForgeProfile.parse("https://git.example.org/alice").fetch.external_id
  ensure
    ENV["FORGE_HOSTS"] = previous
  end
end
