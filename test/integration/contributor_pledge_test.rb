require "test_helper"

class ContributorPledgeTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear
    Rails.application.load_seed
    @version = PledgeVersion.newest_first.first!
  end

  def request_link(address = "contributor@example.test")
    post magic_links_path, params: { email: address }
    assert_redirected_to sign_in_path
    url = URI(ActionMailer::Base.deliveries.last.body.decoded.lines.last.strip)
    get url.request_uri
    assert_response :success
    css_select("input[name='token']").first["value"]
  end

  def login
    token = request_link
    post redeem_magic_links_path, params: { token: token }
    assert_response :redirect
  end

  def request_account_link(address)
    get account_path
    field = css_select("form[action='#{magic_links_path}'] input[name='link']").sole
    post magic_links_path, params: { email: address, link: field["value"] }
    assert_redirected_to account_path
    url = URI(ActionMailer::Base.deliveries.last.body.decoded.lines.last.strip)
    Rack::Utils.parse_query(url.query).fetch("token")
  end

  test "pledge versions are readable through both public interfaces" do
    text = Rails.root.join("pledges/1.0.0.md").read
    payload = { "version" => "1.0.0", "text" => text }
    get root_path
    assert_response :success
    assert_select "#guidelines p:first-child", text.lines.first.strip
    assert_select "#guidelines code", "CONTRIBUTING.md"
    assert_select "#guidelines p:last-child a", "maintainer burnout"
    assert_select "a[href$='/pledges/1.0.0.md']"
    assert_select "meta[property='og:title'][content=?]", "The Contributor Pledge"
    assert_select "meta[property='og:url'][content=?]", root_url
    get pledge_versions_path
    assert_select "a[href=?]", pledge_version_path(@version)
    get pledge_version_path(@version)
    assert_response :success
    assert_select "#guidelines p:first-child", text.lines.first.strip
    get api_pledge_path
    assert_equal payload, response.parsed_body
    get api_pledge_versions_path
    assert_includes response.parsed_body, payload
    get api_pledge_version_path(@version)
    assert_equal payload, response.parsed_body
  end

  test "publishing another version preserves the text and version of an existing signature" do
    login
    post signature_path, params: { pledge_version: @version.number }
    signature = Signature.active.sole
    versions = %w[1.10.0 1.9.0 1.10.0-rc.10+review.1 1.10.0-rc.2]
    versions.each { |number| PledgeVersion.create!(number: number, text: "Edition #{number}") }
    get api_pledge_path
    assert_equal "1.10.0", response.parsed_body["version"]
    get api_pledge_versions_path
    assert_equal %w[1.10.0 1.10.0-rc.10+review.1 1.10.0-rc.2 1.9.0 1.0.0], response.parsed_body.pluck("version")
    get api_pledge_version_path("1.10.0-rc.10+review.1")
    assert_equal "Edition 1.10.0-rc.10+review.1", response.parsed_body.fetch("text")
    post signature_path, params: { pledge_version: @version.number }
    assert_redirected_to root_path
    get api_signatory_path(signature)
    assert_equal @version.number, response.parsed_body.fetch("pledge_version")
    get api_pledge_version_path(@version)
    assert_equal @version.text, response.parsed_body.fetch("text")
  end

  test "the GitHub sign-in form preserves the browser origin with forgery protection enabled" do
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    get sign_in_path
    assert_equal "strict-origin", response.headers["Referrer-Policy"]
    token = css_select("form[action='/auth/github'] input[name='authenticity_token']").sole["value"]
    post "/auth/github", params: { authenticity_token: token }, headers: { "Origin" => request.base_url }
    assert_same Rails.logger, OmniAuth.logger
    assert_response :redirect
    assert_equal "github.com", URI(response.location).host
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  test "email sign-in, private challenges, signing, stable identity lookup and withdrawal" do
    login
    assert_redirected_to root_path(anchor: "sign")
    follow_redirect!
    assert_select "#sign form[action=?] input[name=pledge_version][value=?]", signature_path, @version.number
    assert_empty Signature.all
    post signature_path, params: { pledge_version: @version.number }
    follow_redirect!
    assert_select "h1", "Public signature"
    signature = Signature.active.sole
    assert_no_difference("Signature.count") { post signature_path, params: { pledge_version: @version.number } }
    profile = "https://codeberg.org/reader"
    post identities_path, params: { profile_url: profile }
    follow_redirect!
    code = css_select(".identity code").first.text
    identity = Identity.sole
    get api_signatory_path(signature)
    assert_empty response.parsed_body["identities"]
    assert_not_includes response.body, code
    assert_not_includes response.body, "contributor@example.test"
    endpoint = stub_request(:get, "https://codeberg.org/api/v1/users/reader")
    endpoint.to_return(body: { id: 71, login: "reader", description: "" }.to_json)
    post verify_identity_path(identity)
    assert_nil identity.reload.verified_at
    endpoint.to_return(body: { id: 71, login: "Reader", description: "My profile #{code}" }.to_json)
    post verify_identity_path(identity)
    assert identity.reload.verified_at
    assert_nil identity.challenge
    get api_lookup_path, params: { profile_url: profile }
    assert_equal signature.public_id, response.parsed_body.dig("signature", "id")
    assert_equal "71", response.parsed_body.dig("signature", "identities", 0, "external_id")
    post identities_path, params: { profile_url: "https://codeberg.org/newname" }
    pending = Identity.where(verified_at: nil).sole
    stub_request(:get, "https://codeberg.org/api/v1/users/newname")
      .to_return(body: { id: 71, login: "NewName", description: pending.challenge }.to_json)
    post verify_identity_path(pending)
    get lookup_path, params: { profile_url: "https://codeberg.org/newname" }
    assert_select "a[href=?]", signatory_path(signature)
    assert_equal "NewName", identity.reload.username
    assert_select "p", /Profile last verified/
    get api_lookup_path, params: { profile_url: profile }
    assert_equal false, response.parsed_body["signed"]
    get api_signatories_path
    assert_equal [signature.public_id], response.parsed_body["signatories"].pluck("id")
    delete signature_path
    assert signature.reload.withdrawn_at
    get api_signatories_path
    assert_empty response.parsed_body["signatories"]
    get api_signatory_path(signature)
    assert_response :not_found
    get api_lookup_path, params: { profile_url: "https://codeberg.org/newname" }
    assert_equal false, response.parsed_body["signed"]
  end

  test "repeated email requests preserve the delivered link and cannot prevent renewal" do
    login
    delete session_path
    token = request_link("Contributor@Example.test")
    travel 14.minutes do
      assert_no_emails do
        5.times do
          post magic_links_path, params: { email: "contributor@example.test" }, env: { "REMOTE_ADDR" => "192.0.2.22" }
          assert_redirected_to sign_in_path
        end
      end
      post redeem_magic_links_path, params: { token: token }
      assert_redirected_to account_path
      delete session_path
      post redeem_magic_links_path, params: { token: token }
      assert_redirected_to sign_in_path
    end
    expired = request_link
    travel 16.minutes do
      post redeem_magic_links_path, params: { token: expired }
      assert_redirected_to sign_in_path
      fresh = request_link
      assert_not_equal expired, fresh
      post redeem_magic_links_path, params: { token: fresh }
      assert_redirected_to account_path
    end
    assert_equal 1, User.count
  end

  test "OAuth verifies the GitHub account and keeps its signature across a rename" do
    github_login(77, "contributor")
    assert_redirected_to root_path(anchor: "sign")
    follow_redirect!
    assert_select "#sign form[action=?] button", signature_path, text: "I sign version #{@version.number}"
    assert_empty Signature.all
    identity = Identity.verified.sole
    assert_equal ["github.com", "77", "contributor"], [identity.host, identity.external_id, identity.username]
    post signature_path, params: { pledge_version: @version.number }
    signature = Signature.active.sole
    delete session_path
    github_login(77, "renamed")
    assert_redirected_to account_path
    assert_equal "renamed", identity.reload.username
    assert_equal signature, identity.user.active_signature
    assert_equal 1, User.count
  end

  test "removing a GitHub profile retains sign-in and only explicit linking republishes it" do
    github_login(77, "reader")
    post signature_path, params: { pledge_version: @version.number }
    shared = Signature.active.sole
    delete identity_path(Identity.verified.sole)
    delete session_path
    github_login(77, "renamed")
    assert_redirected_to account_path
    get api_signatory_path(shared)
    assert_empty response.parsed_body.fetch("identities")
    get api_lookup_path, params: { profile_url: "https://github.com/renamed" }
    assert_equal false, response.parsed_body.fetch("signed")
    get account_path
    field = css_select("form[action='/auth/github'] input[name='link_profile']").sole
    github_login(77, "renamed", params: { link_profile: field["value"] })
    get api_lookup_path, params: { profile_url: "https://github.com/renamed" }
    assert_equal shared.public_id, response.parsed_body.dig("signature", "id")
    assert_equal "77", response.parsed_body.dig("signature", "identities", 0, "external_id")
  end

  test "a different signer cannot claim an existing verified account" do
    github_login(77, "contributor")
    first_user = Identity.verified.sole.user
    delete session_path
    login
    post identities_path, params: { profile_url: "https://github.com/contributor" }
    assert_empty Identity.where(verified_at: nil)
    assert_match(/GitHub sign-in/, flash[:alert])
    assert_equal first_user, Identity.verified.sole.user
  end

  test "GitHub sign-in from another account switches to the profile's own account" do
    github_login(77, "contributor")
    first_user = Identity.verified.sole.user
    delete session_path
    login
    github_login(77, "contributor")
    assert_redirected_to account_path
    post signature_path, params: { pledge_version: @version.number }
    assert_equal first_user, Signature.sole.user
    assert_equal first_user, Identity.verified.sole.user
    assert_equal [1, 1], User.order(:id).map { |user| user.authentication_methods.count }
  end

  test "linking a GitHub profile that has its own account combines the two accounts" do
    github_login(77, "contributor")
    post signature_path, params: { pledge_version: @version.number }
    signature = Signature.active.sole
    delete session_path
    login
    get account_path
    field = css_select("form[action='/auth/github'] input[name='link_profile']").sole
    github_login(77, "contributor", params: { link_profile: field["value"] })
    assert_redirected_to account_path
    user = User.sole
    assert_equal %w[email github], user.authentication_methods.pluck(:provider).sort
    assert_equal signature, user.active_signature
    get signatory_path(signature)
    assert_response :success
    get api_signatory_path(signature)
    assert_response :success
    assert_equal signature.public_id, response.parsed_body.fetch("id")
    get api_lookup_path, params: { profile_url: "https://github.com/contributor" }
    assert_equal signature.public_id, response.parsed_body.dig("signature", "id")
    delete session_path
    login
    assert_redirected_to account_path
    assert_equal user, User.sole
  end

  test "ORCID sign-in verifies the iD and publishes it with the signature" do
    get sign_in_path
    assert_select "form[action='/auth/orcid'] button img.inline-icon"
    assert_select "form[action='/auth/orcid'] button", text: "Continue with ORCID"
    orcid_login("0000-0002-1825-0097")
    assert_redirected_to root_path(anchor: "sign")
    identity = Identity.verified.sole
    assert_equal %w[orcid.org 0000-0002-1825-0097 0000-0002-1825-0097], [identity.host, identity.external_id, identity.username]
    post signature_path, params: { pledge_version: @version.number }
    signature = Signature.active.sole
    get api_lookup_path, params: { profile_url: "https://orcid.org/0000-0002-1825-0097" }
    assert_equal signature.public_id, response.parsed_body.dig("signature", "id")
    assert_equal "https://orcid.org/0000-0002-1825-0097", response.parsed_body.dig("signature", "identities", 0, "profile_url")
    get signatory_path(signature)
    assert_select "ul.records li a[href='https://orcid.org/0000-0002-1825-0097']"
    delete session_path
    orcid_login("0000-0002-1825-0097")
    assert_redirected_to account_path
    assert_equal 1, User.count
  end

  test "linking an ORCID iD adds it to an account that signed in with GitHub" do
    github_login(77, "contributor")
    post signature_path, params: { pledge_version: @version.number }
    get account_path
    field = css_select("form[action='/auth/orcid'] input[name='link_profile']").sole
    orcid_login("0000-0002-1694-233X", params: { link_profile: field["value"] })
    assert_redirected_to account_path
    user = User.sole
    assert_equal %w[github orcid], user.authentication_methods.pluck(:provider).sort
    assert_equal %w[github.com orcid.org], user.verified_identities.map(&:host)
    get account_path
    assert_select "form[action='/auth/orcid']", count: 0
    get api_lookup_path, params: { profile_url: "https://orcid.org/0000-0002-1694-233x" }
    assert_equal true, response.parsed_body.fetch("signed")
  end

  test "an ORCID iD is verified by sign-in and a malformed iD is refused" do
    login
    post identities_path, params: { profile_url: "https://orcid.org/0000-0002-1825-0097" }
    assert_match(/ORCID sign-in/, flash[:alert])
    assert_empty Identity.all
    delete session_path
    orcid_login("not-an-orcid-id")
    assert_redirected_to sign_in_path
    assert_match(/ORCID profile/, flash[:alert])
    assert_empty AuthenticationMethod.where(provider: "orcid")
  end

  test "a signed-in contributor adds an email sign-in to the same account" do
    github_login(77, "contributor")
    token = request_account_link("contributor@example.test")
    post redeem_magic_links_path, params: { token: token }
    assert_redirected_to account_path
    user = User.sole
    assert_equal %w[email github], user.authentication_methods.pluck(:provider).sort
    delete session_path
    login
    assert_redirected_to account_path
    assert_equal user, User.sole
  end

  test "adding an email address that has its own account combines the two accounts" do
    login
    post identities_path, params: { profile_url: "https://codeberg.org/reader" }
    delete session_path
    github_login(77, "contributor")
    token = request_account_link("contributor@example.test")
    post redeem_magic_links_path, params: { token: token }
    assert_redirected_to account_path
    assert_equal %w[codeberg.org github.com], User.sole.identities.pluck(:host).sort
  end

  test "combining two signed accounts keeps the earlier signature" do
    github_login(77, "contributor")
    post signature_path, params: { pledge_version: @version.number }
    earlier = Signature.active.sole
    delete session_path
    travel 1.day do
      login
      post signature_path, params: { pledge_version: @version.number }
      later = Signature.active.where.not(id: earlier.id).sole
      github_login(77, "contributor", params: { link_profile: "1" })
      assert_redirected_to account_path
      user = User.sole
      assert_equal earlier, user.active_signature
      assert later.reload.withdrawn_at
      assert_equal user, later.user
      get api_lookup_path, params: { profile_url: "https://github.com/contributor" }
      assert_equal earlier.public_id, response.parsed_body.dig("signature", "id")
      get signatory_path(later)
      assert_redirected_to signatory_path(earlier)
      follow_redirect!
      assert_response :success
      PledgeVersion.create!(number: "1.1.0", text: "Edition 1.1.0")
      post signature_path, params: { pledge_version: "1.1.0" }
      get api_signatory_path(later)
      assert_redirected_to api_signatory_path(earlier)
      follow_redirect!
      assert_equal "1.1.0", response.parsed_body.fetch("pledge_version")
      delete signature_path
      post signature_path, params: { pledge_version: "1.1.0" }
      [earlier, later].each do |old|
        get api_signatory_path(old)
        assert_response :not_found
      end
    end
  end

  test "a merge preserves a voluntary withdrawal even when the surviving signature predates it" do
    github_login(77, "contributor")
    post signature_path, params: { pledge_version: @version.number }
    kept = Signature.active.sole
    delete session_path
    travel 1.day do
      login
      post signature_path, params: { pledge_version: @version.number }
      withdrawn = Signature.active.where.not(id: kept.id).sole
      delete signature_path
      github_login(77, "contributor", params: { link_profile: "1" })
      assert_equal kept, User.sole.active_signature
      [signatory_path(withdrawn), api_signatory_path(withdrawn)].each do |path|
        get path
        assert_response :not_found
      end
    end
  end

  test "successive merges redirect both old URLs directly to the surviving signature" do
    signatures = %w[first second third].map do |name|
      token = request_link("#{name}@example.test")
      post redeem_magic_links_path, params: { token: token }
      post signature_path, params: { pledge_version: @version.number }
      signature = Signature.active.find_by!(user: AuthenticationMethod.find_by!(identifier: "#{name}@example.test").user)
      delete session_path unless name == "third"
      signature
    end
    %w[second first].each do |name|
      token = request_account_link("#{name}@example.test")
      post redeem_magic_links_path, params: { token: token }
      assert_redirected_to account_path
    end
    first, *others = signatures
    assert_equal first, User.sole.active_signature
    others.each do |old|
      get signatory_path(old)
      assert_redirected_to signatory_path(first)
      get api_signatory_path(old)
      assert_redirected_to api_signatory_path(first)
    end
  end

  test "requesting a pending sign-in link from the account page does not authorize a merge" do
    login
    owner = User.sole
    delete session_path
    github_login(77, "contributor")
    other = open_session
    other.post magic_links_path, params: { email: "contributor@example.test" }
    url = URI(ActionMailer::Base.deliveries.last.body.decoded.lines.last.strip)
    assert_no_emails do
      post magic_links_path, params: { email: "contributor@example.test", link: "1" }
    end
    post redeem_magic_links_path, params: { token: Rack::Utils.parse_query(url.query).fetch("token") }
    assert_redirected_to account_path
    assert_equal 2, User.count
    assert_equal owner, AuthenticationMethod.find_by!(identifier: "contributor@example.test").user
    assert_not_equal owner, Identity.verified.sole.user
  end

  test "a link requested in another session does not attach to the signed-in account" do
    github_login(77, "contributor")
    request_account_link("contributor@example.test")
    account = User.sole
    other = open_session
    other.post magic_links_path, params: { email: "other@example.test" }
    url = URI(ActionMailer::Base.deliveries.last.body.decoded.lines.last.strip)
    post redeem_magic_links_path, params: { token: Rack::Utils.parse_query(url.query).fetch("token") }
    assert_not_equal account, AuthenticationMethod.find_by!(identifier: "other@example.test").user
    assert_equal %w[github], account.authentication_methods.pluck(:provider)
  end

  test "an expired account link does not attach a later sign-in link for the same address" do
    github_login(77, "contributor")
    request_account_link("contributor@example.test")
    account = User.sole
    travel 16.minutes do
      other = open_session
      other.post magic_links_path, params: { email: "contributor@example.test" }
      url = URI(ActionMailer::Base.deliveries.last.body.decoded.lines.last.strip)
      post redeem_magic_links_path, params: { token: Rack::Utils.parse_query(url.query).fetch("token") }
      assert_not_equal account, AuthenticationMethod.find_by!(identifier: "contributor@example.test").user
      assert_equal %w[github], account.authentication_methods.pluck(:provider)
    end
  end

  test "only authenticated contributors can sign and consent is bound to the displayed version" do
    post signature_path, params: { pledge_version: @version.number }
    assert_redirected_to sign_in_path
    login
    post signature_path, params: { pledge_version: "out-of-date" }
    assert_redirected_to root_path
    assert_empty Signature.active
  end

  test "expired challenges do not verify even when the profile contains the code" do
    login
    post identities_path, params: { profile_url: "https://gitlab.com/reader" }
    follow_redirect!
    assert_includes response.body, "display name"
    pending = Identity.sole
    stub_request(:get, "https://gitlab.com/api/v4/users?username=reader")
      .to_return(body: [{ id: 17, username: "reader", name: pending.challenge }].to_json)
    travel 31.minutes do
      post verify_identity_path(pending)
      assert_nil pending.reload.verified_at
    end
  end

  test "public lookups use only the registry and tolerate a forge outage" do
    get api_lookup_path, params: { profile_url: "garbage" }
    assert_response 422
    github_login(77, "Reader")
    post signature_path, params: { pledge_version: @version.number }
    delete session_path
    WebMock.reset!
    get api_lookup_path, params: { profile_url: "https://GITHUB.com/rEaDeR/" }
    assert_equal true, response.parsed_body["signed"]
    assert_equal Identity.verified.sole.verified_at.as_json, response.parsed_body.dig("signature", "identities", 0, "verified_at")
    ForgeProfile.hosts.each_key do |host|
      get api_lookup_path, params: { profile_url: "https://#{host}/unknown" }
      assert_equal({ "signed" => false, "signature" => nil }, response.parsed_body)
      get lookup_path, params: { profile_url: "https://#{host}/unknown" }
      assert_select "h2", "No public signature found"
    end
    assert_not_requested :any, %r{https?://}
  end

  test "OAuth reassignment hides the former owner's signature until their new name is verified" do
    github_login(77, "Reader")
    post signature_path, params: { pledge_version: @version.number }
    original = Signature.active.sole
    delete session_path
    github_login(88, "reader")
    get api_lookup_path, params: { profile_url: "https://github.com/Reader" }
    assert_equal false, response.parsed_body.fetch("signed")
    get api_signatory_path(original)
    assert_empty response.parsed_body.fetch("identities")
    delete session_path
    github_login(77, "renamed")
    get api_lookup_path, params: { profile_url: "https://github.com/RENAMED" }
    assert_equal original.public_id, response.parsed_body.dig("signature", "id")
  end

  test "upgrading preserves shared URLs and history until withdrawal" do
    login
    post signature_path, params: { pledge_version: @version.number }
    shared = Signature.active.sole
    next_version = PledgeVersion.create!(number: "1.1.0", text: "Updated pledge")
    post signature_path, params: { pledge_version: next_version.number }
    assert_redirected_to signatory_path(shared)
    get api_signatory_path(shared)
    assert_equal next_version.number, response.parsed_body.fetch("pledge_version")
    assert_equal @version, shared.reload.pledge_version
    assert shared.withdrawn_at?
    delete signature_path
    get signatory_path(shared)
    assert_response :not_found
    post signature_path, params: { pledge_version: next_version.number }
    get api_signatory_path(shared)
    assert_response :not_found
  end

  test "a pending identity on a disabled instance can be removed" do
    original = ENV["FORGE_HOSTS"]
    ENV["FORGE_HOSTS"] = "git.example.org=forgejo"
    login
    post identities_path, params: { profile_url: "https://git.example.org/reader" }
    ENV["FORGE_HOSTS"] = original
    get account_path
    assert_response :success
    assert_select "p", /Verification is unavailable/
    delete identity_path(Identity.sole)
    assert_empty Identity.all
  ensure
    ENV["FORGE_HOSTS"] = original
  end

  test "removing an identity and deleting an account remove the corresponding public records" do
    login
    github_login(77, "reader")
    assert_redirected_to account_path
    post signature_path, params: { pledge_version: @version.number }
    shared = Signature.active.sole
    identity = Identity.sole
    delete session_path
    login_token = request_link("other@example.test")
    post redeem_magic_links_path, params: { token: login_token }
    delete identity_path(identity)
    assert_response :not_found
    delete session_path
    login
    assert_redirected_to account_path
    delete identity_path(identity)
    get api_signatory_path(shared)
    assert_empty response.parsed_body.fetch("identities")
    get edit_account_path
    assert_select "button", "Permanently delete my account"
    delete account_path
    get account_path
    assert_redirected_to sign_in_path
    assert_empty AuthenticationMethod.where(user_id: shared.user_id)
    assert_empty Signature.where(user_id: shared.user_id)
    assert_not User.exists?(shared.user_id)
    get api_signatory_path(shared)
    assert_response :not_found
  end

  test "page numbers preserve the order of active signatures" do
    signatures = Array.new(52) { User.create!.sign!(@version) }
    signatures.last.user.withdraw!
    get api_signatories_path
    assert_equal signatures[1..50].reverse.map(&:public_id), response.parsed_body.fetch("signatories").pluck("id")
    assert_equal 2, response.parsed_body.fetch("next_page")
    get api_signatories_path, params: { page: 2 }
    assert_equal [signatures.first.public_id], response.parsed_body.fetch("signatories").pluck("id")
    assert_nil response.parsed_body.fetch("next_page")
    get api_signatories_path, params: { page: 10_000_000 }
    assert_empty response.parsed_body.fetch("signatories")
  end

  test "an expired unclaimed email address is discarded when another link is issued" do
    request_link("typo@example.test")
    travel 16.minutes do
      login
      assert_not AuthenticationMethod.exists?(identifier: "typo@example.test")
      assert_equal 1, User.count
    end
  end

  test "explicit forge checks are limited per account" do
    login
    post identities_path, params: { profile_url: "https://codeberg.org/reader" }
    pending = Identity.sole
    endpoint = stub_request(:get, "https://codeberg.org/api/v1/users/reader").to_return(status: 404)
    10.times { post verify_identity_path(pending) }
    post verify_identity_path(pending)
    assert_response :too_many_requests
    assert_requested endpoint, times: 10
  end

  test "the browser receives a same origin content security policy" do
    get root_path
    assert_includes response.headers.fetch("Content-Security-Policy"), "default-src 'self'"
  end

  test "a mail transport failure allows a new sign-in attempt" do
    original = SignInMailer.delivery_method
    SignInMailer.delivery_method = Class.new do
      def initialize(settings); end
      def deliver!(mail)
        raise Net::SMTPServerBusy, "unavailable"
      end
    end
    post magic_links_path, params: { email: "reader@example.test" }
    assert_redirected_to sign_in_path
    assert_match(/Email delivery failed/, flash[:alert])
    assert_equal 0, User.count
    SignInMailer.delivery_method = original
    token = request_link("reader@example.test")
    post redeem_magic_links_path, params: { token: token }
    assert_redirected_to root_path(anchor: "sign")
  ensure
    SignInMailer.delivery_method = original
  end
end
