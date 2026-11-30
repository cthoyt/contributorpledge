class AuthenticationMethod < ApplicationRecord
  class IdentityConflict < StandardError; end
  OAUTH_PROVIDERS = { "github" => "GitHub", "orcid" => "ORCID" }.freeze
  ORCID_ID = /\A\d{4}-\d{4}-\d{4}-\d{3}[\dX]\z/

  belongs_to :user, optional: true

  def self.issue_email_link!(address)
    identifier = address.to_s.strip.downcase
    unless identifier.bytesize <= 254 && URI::MailTo::EMAIL_REGEXP.match?(identifier)
      raise ArgumentError, "Enter a valid email address."
    end
    transaction do
      expired = where(user_id: nil, expires_at: ..Time.current).limit(100).lock("FOR UPDATE SKIP LOCKED").pluck(:id)
      where(id: expired).delete_all if expired.any?
      method = lock.find_or_create_by!(provider: "email", identifier: identifier)
      [method, method.issue_token!]
    end
  end

  def issue_token!
    return if token_digest.present? && expires_at&.future?

    token = SecureRandom.urlsafe_base64(32)
    update!(token_digest: Digest::SHA256.hexdigest(token), expires_at: 15.minutes.from_now)
    token
  end

  def cancel_delivery!(token)
    AuthenticationMethod.where(id: id, token_digest: Digest::SHA256.hexdigest(token))
                        .update_all(token_digest: nil, expires_at: Time.current)
  end

  def self.redeem(token, link_to: nil, link_token: nil)
    digest = Digest::SHA256.hexdigest(token.to_s)
    link_to = nil unless digest == link_token
    transaction do
      methods = where(provider: "email", token_digest: digest)
      method = link_method(link_to, methods) { methods.lock.where(expires_at: Time.current..).take }
      if method
        method.update!(user: method.user || link_to || User.new, token_digest: nil, expires_at: nil)
        method.user
      end
    end
  end

  def self.oauth_providers
    OAUTH_PROVIDERS.select do |provider, _|
      ENV["#{provider.upcase}_CLIENT_ID"].present? && ENV["#{provider.upcase}_CLIENT_SECRET"].present?
    end
  end

  def self.oauth!(auth, current_user, link_profile: false)
    uid = auth.uid.to_s
    host, username, uid_format =
      case auth.provider.to_s
      when "github" then ["github.com", auth.info.nickname, /\A[0-9]+\z/]
      when "orcid" then [ForgeProfile.orcid_host, uid, ORCID_ID]
      end
    raise IdentityConflict unless uid_format && uid.match?(uid_format)
    profile = ForgeProfile.parse("https://#{host}/#{username}")

    transaction do
      attributes = { provider: auth.provider.to_s, identifier: uid }
      method = link_method(link_profile && current_user, where(attributes)) do
        create_or_find_by!(attributes) { |row| row.user = current_user || User.new }
      end

      Identity.record_verification!(method.user, profile.host, profile.username, uid,
                                    create_missing: method.previously_new_record? || (current_user && link_profile))
      method.user
    end
  end

  def self.link_method(target, methods)
    return yield unless target

    # Lock both users before the method, since a merge moves every method the source owns.
    owner_id = methods.pick(:user_id)
    locked_ids = User.where(id: [target.id, owner_id]).order(:id).lock.pluck(:id)
    raise IdentityConflict unless locked_ids.include?(target.id)

    method = yield
    if method&.user_id && method.user_id != target.id
      raise IdentityConflict unless locked_ids.include?(method.user_id)
      target.absorb!(method.user)
      method.reload
    end
    method
  end
end
