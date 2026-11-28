require "test_helper"
require "yaml"

class OpenapiTest < ActionDispatch::IntegrationTest
  test "the footer opens the HTML API reference and links to the machine-readable specification" do
    Rails.application.load_seed
    get root_path
    assert_response :success
    docs = css_select("footer a").find { |link| link.text == "API documentation" }
    get docs["href"]
    assert_response :success
    assert_equal "text/html", response.media_type
    assert_select "h1", "Public API documentation"
    assert_select "a[href='/openapi.yml']"
    spec = YAML.safe_load_file(Rails.root.join("public/openapi.yml"))
    spec.fetch("paths").each_key do |path|
      assert_select "code", text: "GET /api/v1#{path}"
    end
  end

  test "public pages link to the API reference" do
    Rails.application.load_seed
    signature = User.create!.sign!(PledgeVersion.newest_first.first!)
    [pledge_versions_path, signatories_path, signatory_path(signature)].each do |path|
      get path
      assert_response :success
      assert_select "footer a[href=?]", api_documentation_path, text: "API documentation"
      assert_select "a[href^='/api/v1/']", count: 0
    end
  end

  test "the published OpenAPI document covers the public API routes" do
    get "/openapi.yml"
    assert_response :success
    spec = YAML.safe_load(response.body)
    base = spec.fetch("servers").sole.fetch("url")
    assert_equal "/api/v1", base

    documented = spec.fetch("paths").flat_map do |path, operations|
      operations.keys.map { |verb| [verb.upcase, base + path.gsub(/\{\w+\}/, ":param")] }
    end
    routes = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      [route.verb, path.gsub(/:\w+/, ":param")] if path.start_with?("#{base}/")
    end
    assert_equal routes.sort, documented.sort
  end
end
