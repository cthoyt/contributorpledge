class AuthenticationMethod < ApplicationRecord
  class IdentityConflict < StandardError; end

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

  def self.redeem(token)
    transaction do
      method = lock.where(provider: "email", expires_at: Time.current..)
                   .find_by(token_digest: Digest::SHA256.hexdigest(token.to_s))
      if method
        method.update!(user: method.user || User.new, token_digest: nil, expires_at: nil)
        method.user
      end
    end
  end

  def self.github!(auth, current_user, link_profile: false)
    uid = auth.uid.to_s
    profile = ForgeProfile.parse("https://github.com/#{auth.info.nickname}")
    raise IdentityConflict unless uid.match?(/\A[0-9]+\z/)

    transaction do
      method = create_or_find_by!(provider: "github", identifier: uid) do |row|
        row.user = current_user || User.new
      end
      raise IdentityConflict if current_user && method.user_id != current_user.id

      Identity.record_verification!(method.user, profile.host, profile.username, uid,
                                    create_missing: method.previously_new_record? || (current_user && link_profile))
      method.user
    end
  end
end
