module OmniAuth
  module Strategies
    class Orcid < OmniAuth::Strategies::OAuth2
      option :name, "orcid"
      option :client_options, site: "https://#{ENV.fetch('ORCID_HOST', 'orcid.org')}",
                              authorize_url: "/oauth/authorize", token_url: "/oauth/token", auth_scheme: :request_body

      # ORCID returns the authenticated iD in the token response.
      uid { access_token.params["orcid"] }
    end
  end
end

OmniAuth.config.logger = Rails.logger
OmniAuth.config.full_host = "https://#{ENV.fetch('APP_HOST')}" if Rails.env.production?
OmniAuth.config.allowed_request_methods = [:post]
OmniAuth.config.on_failure = ->(env) { Rack::Response.new([], 302, "location" => "/sign-in?failed=1").finish }
Rails.application.config.middleware.use OmniAuth::Builder do
  provider :github, ENV["GITHUB_CLIENT_ID"], ENV["GITHUB_CLIENT_SECRET"], scope: ""
  provider :orcid, ENV["ORCID_CLIENT_ID"], ENV["ORCID_CLIENT_SECRET"], scope: "/authenticate"
end
