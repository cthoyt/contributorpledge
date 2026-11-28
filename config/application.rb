require_relative "boot"
require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "action_mailer/railtie"
require "sprockets/railtie"
require "rails/test_unit/railtie"

Bundler.require(*Rails.groups)

module ContributorPledge
  class Application < Rails::Application
    config.load_defaults 8.1
    config.content_security_policy do |policy|
      policy.default_src :self
      policy.object_src :none
      policy.base_uri :none
      policy.frame_ancestors :none
    end
    config.time_zone = "UTC"
    config.active_job.queue_adapter = Rails.env.test? ? :test : :solid_queue
    config.solid_queue.preserve_finished_jobs = false
    config.filter_parameters += %i[email token challenge]
    config.action_dispatch.default_headers["Referrer-Policy"] = "strict-origin"
    config.action_mailer.default_options = { from: ENV.fetch("MAIL_FROM", "pledge@localhost") }
    config.action_mailer.default_url_options = {
      host: ENV.fetch("APP_HOST", "localhost:3000"),
      protocol: Rails.env.production? ? "https" : "http"
    }
    config.session_store :cookie_store, key: "_contributor_pledge", expire_after: 30.days
    config.cache_store = :memory_store
  end
end
