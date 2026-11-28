class Identity < ApplicationRecord
  class VerificationError < StandardError; end
  belongs_to :user
  scope :verified, -> { where.not(verified_at: nil) }
  scope :named, ->(host, username) { where(host: host).where("lower(username) = ?", username.downcase) }
  after_save :refresh_github_checks, if: -> { saved_change_to_verified_at&.include?(nil) }
  after_destroy :refresh_github_checks, if: :verified_at?

  def profile_url
    "https://#{host}/#{username}"
  end

  def refresh_github_checks
    GithubCheck.refresh_for_authors([external_id]) if host == "github.com" && (destroyed? || user.active_signature)
  end

  def self.begin_verification!(user, profile)
    profile.require_challenge!
    user.with_lock do
      pending = user.identities.named(profile.host, profile.username).where(external_id: nil).first_or_initialize
      pending.update!(host: profile.host, username: profile.username,
                      challenge: "pledge-#{SecureRandom.hex(12)}", expires_at: 30.minutes.from_now)
      pending
    end
  end

  def verify!
    return if verified_at?
    raise VerificationError, "Request a new code for this profile." unless expires_at&.future?
    account = ForgeProfile.parse(profile_url).fetch
    with_lock do
      return if verified_at?
      raise VerificationError, "Request a new code for this profile." unless expires_at&.future?
      unless challenge.present? && account.challenge_text.include?(challenge)
        raise VerificationError, "The code is missing from the public profile."
      end
      Identity.record_verification!(user, account.host, account.username, account.external_id, pending: self)
    end
  rescue ActiveRecord::RecordNotUnique
    raise VerificationError, "This profile has already been verified."
  end

  def self.record_verification!(user, host, username, external_id, pending: nil, create_missing: true)
    transaction do
      identity = lock.find_by(host: host, external_id: external_id) || pending
      if identity&.user_id && identity.user_id != user.id
        raise VerificationError, "This profile is already linked to another account."
      end
      verified.named(host, username).where.not(external_id: external_id).lock.take&.update!(verified_at: nil)
      next unless identity || create_missing

      identity ||= new
      identity.update!(user: user, host: host, username: username, external_id: external_id,
                       verified_at: Time.current, challenge: nil, expires_at: nil)
      pending.destroy! if pending && pending != identity
    end
  end

  def self.lookup(profile)
    verified.named(profile.host, profile.username).eager_load(user: { active_signature: :pledge_version }).take
  end

  def public_data
    { host: host, username: username, external_id: external_id, profile_url: profile_url, verified_at: verified_at }
  end
end
