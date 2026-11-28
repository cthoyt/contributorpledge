require "test_helper"
require "puma/configuration"

class PumaConfigurationTest < ActiveSupport::TestCase
  test "Puma defaults to port 3000 and honors PORT" do
    original = ENV.delete("PORT")
    assert_equal 3000, configured_port
    ENV["PORT"] = "5000"
    assert_equal 5000, configured_port
  ensure
    ENV["PORT"] = original
  end

  def configured_port
    config = Puma::Configuration.new(config_files: [Rails.root.join("config/puma.rb").to_s])
    URI(config.clamp[:binds].sole).port
  end
end
