Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.assume_ssl = true
  config.force_ssl = true
  config.hosts << ENV.fetch("APP_HOST")
  config.log_level = :info
  config.logger = ActiveSupport::TaggedLogging.logger(STDOUT)
  config.public_file_server.headers = { "Cache-Control" => "public, max-age=3600" }
  config.assets.compile = false
  config.action_mailer.default_options = { from: ENV.fetch("MAIL_FROM") }
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = {
    address: ENV.fetch("SMTP_ADDRESS"),
    port: ENV.fetch("SMTP_PORT", 587).to_i,
    user_name: ENV["SMTP_USERNAME"],
    password: ENV["SMTP_PASSWORD"],
    domain: ENV.fetch("APP_HOST"),
    open_timeout: 3,
    read_timeout: 5,
    enable_starttls: true
  }.compact
end
