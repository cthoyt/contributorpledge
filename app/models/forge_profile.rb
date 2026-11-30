require "json"
require "net/http"
require "uri"

class ForgeProfile
  class Error < StandardError; end
  class InvalidURL < Error; end
  class NotFound < Error
    def initialize
      super("The forge could not find this profile.")
    end
  end

  class Unavailable < Error
    def initialize
      super("The forge could not provide this profile. Try again later.")
    end
  end

  DEFAULT_HOSTS = {
    "github.com" => "github",
    "gitlab.com" => "gitlab",
    "codeberg.org" => "forgejo",
    "gitea.com" => "gitea"
  }.freeze
  REQUEST_TIMEOUT = 8
  USERNAME = /\A[a-z\d_-][a-z\d_.-]{0,254}\z/i

  attr_reader :host, :username, :external_id, :challenge_text

  def self.hosts
    extra = ENV.fetch("FORGE_HOSTS", "").split(",").to_h do |entry|
      host, software = entry.strip.downcase.split("=", 2)
      unless host.match?(/\A[a-z0-9-]+(?:\.[a-z0-9-]+)+\z/) && DEFAULT_HOSTS.value?(software)
        raise ArgumentError, "Expected FORGE_HOSTS entries such as git.example.org=gitlab"
      end
      [host, software]
    end
    DEFAULT_HOSTS.merge(extra, orcid_host => "orcid")
  end

  def self.orcid_host
    ENV.fetch("ORCID_HOST", "orcid.org")
  end

  # Hosts verified by OAuth sign-in, with the provider that verifies each.
  def self.sign_in_hosts
    { "github.com" => "github", orcid_host => "orcid" }
  end

  def self.challenge_hosts
    hosts.keys - sign_in_hosts.keys
  end

  def self.parse(value)
    uri = URI.parse(value.to_s.strip)
    host = uri.host&.downcase
    username = uri.path.to_s.delete_prefix("/").delete_suffix("/")
    unless uri.is_a?(URI::HTTPS) && uri.port == 443 && !uri.userinfo && !uri.query &&
        !uri.fragment && hosts.key?(host) && USERNAME.match?(username)
      raise InvalidURL, "Enter a supported forge profile URL."
    end
    new(host, username)
  rescue URI::InvalidURIError
    raise InvalidURL, "Enter a supported forge profile URL."
  end

  def initialize(host, username, external_id: nil, challenge_text: nil)
    @host = host
    @username = username
    @external_id = external_id
    @challenge_text = challenge_text
  end

  def url
    "https://#{host}/#{username}"
  end

  def challenge_field
    self.class.hosts.fetch(host) == "gitlab" ? "display name" : "bio"
  end

  def require_challenge!
    provider = AuthenticationMethod::OAUTH_PROVIDERS[self.class.sign_in_hosts[host]]
    raise InvalidURL, "Use #{provider} sign-in to verify a #{host} account." if provider
  end

  def fetch
    require_challenge!
    case self.class.hosts.fetch(host)
    when "github"
      data = read_json("https://#{host}/api/v3/users/#{username}")
      from_account(data, "login", "bio")
    when "gitlab"
      users = read_json("https://#{host}/api/v4/users?username=#{username}")
      raise Unavailable unless users.is_a?(Array)
      account = users.find { |u| u.is_a?(Hash) && username.casecmp?(u["username"].to_s) }
      raise NotFound unless account
      from_account(account, "username", "name")
    when "forgejo", "gitea"
      data = read_json("https://#{host}/api/v1/users/#{username}")
      from_account(data, "login", "description")
    end
  end

  def from_account(account, login_field, text_field)
    raise Unavailable unless account.is_a?(Hash)
    login = account[login_field]
    id = account["id"]
    unless login.is_a?(String) && username.casecmp?(login) && id.is_a?(Integer) && id.positive?
      raise Unavailable
    end
    self.class.new(host, login, external_id: id.to_s, challenge_text: account[text_field].to_s)
  end

  def read_json(address)
    uri = URI.parse(address)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = 3
    http.read_timeout = 5
    http.max_retries = 0
    request = Net::HTTP::Get.new(uri, "Accept" => "application/json", "User-Agent" => "ContributorPledge")
    body = +""
    Timeout.timeout(REQUEST_TIMEOUT) do
      http.request(request) do |response|
        raise NotFound if response.code == "404"
        raise Unavailable unless response.code == "200"
        response.read_body do |part|
          body << part
          raise Unavailable if body.bytesize > 131_072
        end
      end
    end
    JSON.parse(body)
  rescue SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
      Net::HTTPBadResponse, Net::ProtocolError, JSON::ParserError
    raise Unavailable
  end
end
