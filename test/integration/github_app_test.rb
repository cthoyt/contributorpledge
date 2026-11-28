require "test_helper"

class GithubAppTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  API = "https://api.github.com"
  REPO = "#{API}/repositories/43"
  SHA = "a" * 40
  KEY = OpenSSL::PKey::RSA.generate(2048)

  setup do
    json_headers = { "Content-Type" => "application/json" }
    @settings = { "GITHUB_APP_ID" => "17", "GITHUB_APP_PRIVATE_KEY" => KEY.to_pem,
                  "GITHUB_APP_WEBHOOK_SECRET" => "webhook-secret", "GITHUB_APP_SLUG" => "pledge-test" }
    @old_settings = ENV.to_h.slice(*@settings.keys)
    ENV.update(@settings)
    Rails.application.load_seed
    @version = PledgeVersion.newest_first.first!
    @grant = stub_request(:post, "#{API}/app/installations/12/access_tokens")
      .with(body: { repository_ids: [43], permissions: { pull_requests: "read", checks: "write" } }) do |request|
        jwt = request.headers.fetch("Authorization").delete_prefix("Bearer ")
        JWT.decode(jwt, KEY.public_key, true, algorithm: "RS256").first.fetch("iss") == "17"
      end.to_return(headers: json_headers, body: { token: "installation-token", repositories: [{ id: 43, full_name: "pledge/project" }] }.to_json)
    @author = { id: 77, type: "User", login: "changed-name" }
    @pull = { number: 7, state: "open", user: @author, base: { repo: { id: 43 } }, head: { sha: SHA } }
    @pull_request = stub_request(:get, "#{REPO}/pulls/7").with(headers: { "Authorization" => "Bearer installation-token" })
      .to_return { { headers: json_headers, body: @pull.to_json } }
    @runs = []
    stub_request(:get, %r{#{REPO}/commits/[a-f0-9]+/check-runs}).with(query: {
      check_name: "Contributor Pledge", app_id: "17", filter: "all", per_page: "100"
    }).to_return { { headers: json_headers, body: { check_runs: @runs }.to_json } }
    @created = []
    @updated = []
    stub_request(:post, "#{REPO}/check-runs").to_return do |request|
      @created << JSON.parse(request.body)
      { headers: json_headers, status: 201, body: { id: 100 + @created.size }.to_json }
    end
    stub_request(:patch, %r{#{REPO}/check-runs/\d+}).to_return do |request|
      @updated << [request.uri.path, JSON.parse(request.body)]
      { body: "{}" }
    end
  end

  teardown do
    @settings.each_key { |key| ENV[key] = @old_settings[key] }
  end

  def deliver(event, action, fields = {}, valid: true)
    payload = { action: action, installation: { id: 12 }, repository: { id: 43 }, sender: { id: 88 } }.merge(fields)
    body = JSON.generate(payload)
    secret = valid ? @settings.fetch("GITHUB_APP_WEBHOOK_SECRET") : "wrong-secret"
    post github_webhook_path, params: body, headers: {
      "CONTENT_TYPE" => "application/json", "X-GitHub-Event" => event,
      "X-Hub-Signature-256" => "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, body)
    }
  end

  def deliver_pull(action = "opened", payload = @pull)
    deliver("pull_request", action, { number: 7, pull_request: payload })
    assert_response :accepted
  end

  def rerun(app_id: 17, external_id: "pledge:43:7")
    deliver("check_run", "rerequested", { check_run: { app: { id: app_id }, name: "Contributor Pledge",
                                                     id: 101, head_sha: SHA, external_id: external_id, pull_requests: [] } })
  end

  test "signed webhook, GitHub sign-in and signing update the same failed run" do
    deliver_pull
    assert_empty GithubCheck.all
    perform_enqueued_jobs
    failed = @created.sole
    assert_equal ["Contributor Pledge", SHA, "failure", "completed"],
                 failed.values_at("name", "head_sha", "conclusion", "status")
    pledge_url = URI(failed.fetch("details_url"))
    get pledge_url.request_uri
    assert_select "##{pledge_url.fragment} p"
    github_login(77, "original-name")
    perform_enqueued_jobs { post signature_path, params: { pledge_version: @version.number } }
    path, signed = @updated.sole
    assert_equal "/repositories/43/check-runs/101", path
    assert_equal "success", signed.fetch("conclusion")
    get URI(signed.fetch("details_url")).request_uri
    assert_response :success
    assert_equal Signature.active.sole.public_id, GithubCheck.sole.signature_public_id
  end

  test "only the verified GitHub ID of the author counts, even after a rename" do
    signer = User.create!
    signer.sign!(@version)
    signer.identities.create!(host: "github.com", external_id: "88", username: "changed-name", verified_at: Time.current)
    signer.identities.create!(host: "gitlab.com", external_id: "77", username: "another", verified_at: Time.current)
    perform_enqueued_jobs { deliver_pull }
    assert_equal "failure", @created.sole.fetch("conclusion")
    perform_enqueued_jobs { github_login(77, "former-name") }
    identity = Identity.verified.find_by!(host: "github.com", external_id: "77")
    perform_enqueued_jobs { identity.user.sign!(@version) }
    assert_equal "success", @updated.last.last.fetch("conclusion")
    identity.user.withdraw!
    perform_enqueued_jobs { rerun }
    assert_equal "failure", @updated.last.last.fetch("conclusion")
    assert_equal 1, @created.size
  end

  test "duplicate and out-of-order deliveries use the current head of an open pull request" do
    perform_enqueued_jobs { 2.times { deliver_pull } }
    stale = @pull.deep_dup
    @pull[:head][:sha] = "b" * 40
    perform_enqueued_jobs { deliver_pull("synchronize") }
    perform_enqueued_jobs { deliver_pull("closed", stale) }
    assert_equal [SHA, "b" * 40], @created.pluck("head_sha")
    assert_equal 102, GithubCheck.sole.run_id
    assert_empty @updated
    @pull[:state] = "closed"
    perform_enqueued_jobs { deliver_pull("closed") }
    perform_enqueued_jobs { deliver_pull("opened", stale) }
    assert_empty GithubCheck.all
    @pull[:state] = "open"
    @runs = [{ id: 102, external_id: "pledge:43:7" }]
    perform_enqueued_jobs { deliver_pull("reopened") }
    assert_equal 102, GithubCheck.sole.run_id
    assert_equal 2, @created.size
  end

  test "a retry recovers a run created before the response was lost" do
    @runs = [{ id: 56, external_id: "pledge:43:8" }, { id: 201, external_id: "pledge:43:7" }]
    perform_enqueued_jobs { deliver_pull }
    assert_equal 201, GithubCheck.sole.run_id
    assert_equal "/repositories/43/check-runs/201", @updated.sole.first
    assert_empty @created
  end

  %w[withdraw unlink delete_account reassign_username].each do |change|
    test "#{change} turns the author's existing green check red" do
      github_login(77, "author")
      post signature_path, params: { pledge_version: @version.number }
      perform_enqueued_jobs { deliver_pull }
      assert_equal "success", @created.sole.fetch("conclusion")
      perform_enqueued_jobs do
        case change
        when "withdraw" then delete signature_path
        when "unlink" then delete identity_path(Identity.verified.sole)
        when "delete_account" then delete account_path
        when "reassign_username"
          delete session_path
          github_login(88, "author")
        end
      end
      path, result = @updated.sole
      assert_equal "/repositories/43/check-runs/101", path
      assert_equal "failure", result.fetch("conclusion")
      assert_nil GithubCheck.sole.signature_public_id
    end
  end

  test "a reinstall takes over the existing run despite missed and late uninstall events" do
    perform_enqueued_jobs { deliver_pull }
    original = GithubCheck.sole
    @runs = [{ id: 101, external_id: "pledge:43:7" }]
    stub_request(:post, "#{API}/app/installations/19/access_tokens")
      .to_return(headers: { "Content-Type" => "application/json" }, body: { token: "installation-token" }.to_json)
    perform_enqueued_jobs do
      deliver("pull_request", "reopened", { installation: { id: 19 }, number: 7, pull_request: @pull })
      assert_response :accepted
    end
    assert_equal [original.id, 19, 101], GithubCheck.pluck(:id, :installation_id, :run_id).sole
    stub_request(:post, "#{API}/app/installations/12/access_tokens").to_return(status: 404)
    perform_enqueued_jobs do
      deliver_pull
      deliver("installation", "deleted")
      github_login(77, "author")
      post signature_path, params: { pledge_version: @version.number }
    end
    assert_equal 19, GithubCheck.sole.installation_id
    assert_equal "success", @updated.last.last.fetch("conclusion")
    assert_equal 1, @created.size
  end

  test "sites without an installation URL omit the GitHub App links from the homepage" do
    ENV.delete("GITHUB_APP_SLUG")
    get root_path
    assert_select "a[href=?]", github_app_path, count: 0
  end

  test "linking GitHub after signing updates an outstanding failure" do
    perform_enqueued_jobs { deliver_pull }
    post magic_links_path, params: { email: "signed@example.test" }
    get URI(ActionMailer::Base.deliveries.last.body.decoded.lines.last.strip).request_uri
    post redeem_magic_links_path, params: { token: css_select("input[name='token']").sole["value"] }
    post signature_path, params: { pledge_version: @version.number }
    perform_enqueued_jobs { github_login(77, "author", params: { link_profile: "1" }) }
    assert_equal "success", @updated.sole.last.fetch("conclusion")
  end

  test "a GitHub outage retries without publishing a pledge failure" do
    stub_request(:post, "#{API}/app/installations/12/access_tokens").to_return(status: 503).then
      .to_return(headers: { "Content-Type" => "application/json" }, body: { token: "installation-token" }.to_json)
    deliver_pull
    perform_enqueued_jobs(at: Time.current)
    assert_empty @created
    assert_enqueued_jobs 1, only: GithubCheckJob
    perform_enqueued_jobs
    assert_equal "failure", @created.sole.fetch("conclusion")
  end

  test "run and suite reruns work without a pull request in the payload" do
    perform_enqueued_jobs { deliver_pull }
    assert_no_enqueued_jobs { rerun(app_id: 18) }
    perform_enqueued_jobs { rerun }
    perform_enqueued_jobs do
      deliver("check_suite", "rerequested", { check_suite: { app: { id: 17 }, head_sha: SHA, pull_requests: [] } })
    end
    assert_equal 2, @updated.size
    assert_equal 1, @created.size
  end

  test "a rerun rebuilds missing tracking and updates the requested run" do
    perform_enqueued_jobs { deliver_pull }
    external_id = @created.sole.fetch("external_id")
    perform_enqueued_jobs { deliver("installation", "deleted") }
    assert_empty GithubCheck.all
    github_login(77, "author")
    post signature_path, params: { pledge_version: @version.number }

    assert_no_enqueued_jobs { rerun(external_id: "pledge:99:7") }
    perform_enqueued_jobs { rerun(external_id: external_id) }
    assert_response :accepted
    check = GithubCheck.sole
    assert_equal [43, 7, 77, 101, SHA], [check.repository_id, check.pull_number, check.author_id, check.run_id, check.head_sha]
    path, result = @updated.sole
    assert_equal "/repositories/43/check-runs/101", path
    assert_equal "success", result.fetch("conclusion")
    assert_equal 1, @created.size
  end

  test "recovering a rerun after a push checks the current head" do
    @pull[:head][:sha] = "b" * 40
    perform_enqueued_jobs { rerun }
    assert_empty @updated
    assert_equal @pull[:head][:sha], @created.sole.fetch("head_sha")
  end

  test "bot-authored pull requests pass without a pledge on creation and rerun" do
    @pull[:user] = { id: 99, type: "Bot", login: "dependabot[bot]" }
    perform_enqueued_jobs { 2.times { deliver_pull } }
    created = @created.sole
    assert_equal ["Contributor Pledge", SHA, "completed", "success"], created.values_at("name", "head_sha", "status", "conclusion")
    assert_equal "Bot-authored pull request — pledge not required.", created.dig("output", "summary")
    assert_empty @updated

    perform_enqueued_jobs { rerun }
    path, result = @updated.sole
    assert_equal "/repositories/43/check-runs/101", path
    assert_equal "success", result.fetch("conclusion")
    assert_equal created.fetch("output"), result.fetch("output")
  end

  test "a bot updating a human-authored pull request does not exempt the author" do
    perform_enqueued_jobs do
      deliver("pull_request", "synchronize", { number: 7, pull_request: @pull, sender: { id: 99, type: "Bot" } })
    end
    assert_equal "failure", @created.sole.fetch("conclusion")
  end

  test "invalid signatures and unrelated events do not enqueue work" do
    assert_no_enqueued_jobs do
      deliver("pull_request", "opened", { number: 7, pull_request: @pull }, valid: false)
      assert_response :unauthorized
      deliver("check_run", "completed")
      assert_response :accepted
      ENV.delete("GITHUB_APP_WEBHOOK_SECRET")
      deliver("ping", nil)
      assert_response :service_unavailable
    end
    assert_not_requested @grant
  end

  test "repository changes and uninstallations clean up only affected checks" do
    other = GithubCheck.create!(installation_id: 13, repository_id: 44, author_id: 77, pull_number: 9)
    removed = { repositories_removed: [{ id: 43 }] }
    stub_request(:get, "#{REPO}/installation").to_return(headers: { "Content-Type" => "application/json" },
                                                         body: { id: 12 }.to_json)
    perform_enqueued_jobs do
      deliver("installation", "created")
      deliver("installation_repositories", "added", { repositories_added: [{ id: 43 }] })
      deliver_pull
      deliver("installation_repositories", "removed", removed)
    end
    assert_equal 2, GithubCheck.count
    @grant.to_return(status: 422, body: { message: "Repository not accessible to the installation" }.to_json)
    stub_request(:get, "#{REPO}/installation").to_return(status: 404)
    perform_enqueued_jobs { deliver("installation_repositories", "removed", removed) }
    assert_equal other, GithubCheck.sole
    perform_enqueued_jobs { deliver_pull }
    assert_equal other, GithubCheck.sole
    perform_enqueued_jobs { deliver("installation", "deleted", { installation: { id: 13 } }) }
    assert_empty GithubCheck.all
  end

  test "maintainers can find the installation link and required check instructions" do
    get root_path
    assert_select "aside.side-panel a[href=?] + hr + p", signatories_path, text: /whether the author of a pull request has signed/
    assert_select "aside.side-panel p + a.button[href=?]", github_app_path, text: "Set up the GitHub App"
    assert_select "footer a[href=?]", github_app_path
    get github_app_path
    assert_response :success
    assert_select "a[href=?]", "https://github.com/apps/pledge-test/installations/new"
    assert_select "h2", "Require a signature before merging"
    assert_match(/advisory by default/, response.body)
  end
end
