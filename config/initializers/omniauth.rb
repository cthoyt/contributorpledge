OmniAuth.config.logger = Rails.logger
OmniAuth.config.full_host = "https://#{ENV.fetch('APP_HOST')}" if Rails.env.production?
OmniAuth.config.allowed_request_methods = [:post]
OmniAuth.config.on_failure = ->(env) { Rack::Response.new([], 302, "location" => "/sign-in?failed=1").finish }
Rails.application.config.middleware.use OmniAuth::Builder do
  provider :github, ENV["GITHUB_CLIENT_ID"], ENV["GITHUB_CLIENT_SECRET"], scope: ""
end
