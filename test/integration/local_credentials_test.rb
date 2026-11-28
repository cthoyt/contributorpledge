require "test_helper"
require "tmpdir"

class LocalCredentialsTest < ActiveSupport::TestCase
  test "a development boot reads OAuth credentials from the checkout's .env" do
    Dir.mktmpdir do |checkout|
      FileUtils.cp_r(Rails.root.join("config"), checkout)
      FileUtils.cp_r(Rails.root.join("bin"), checkout)
      FileUtils.cp(Rails.root.join("config.ru"), checkout)
      File.write(File.join(checkout, ".env"), "GITHUB_CLIENT_ID=local-client\nGITHUB_CLIENT_SECRET=local-secret\n")

      env = { "RAILS_ENV" => "development", "BUNDLE_GEMFILE" => Rails.root.join("Gemfile").to_s,
              "GITHUB_CLIENT_ID" => nil, "GITHUB_CLIENT_SECRET" => nil }
      check = 'exit(ENV["GITHUB_CLIENT_ID"] == "local-client" && ENV["GITHUB_CLIENT_SECRET"] == "local-secret")'
      assert system(env, RbConfig.ruby, "bin/rails", "runner", check, chdir: checkout)
    end
  end
end
