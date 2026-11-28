class User < ApplicationRecord
  has_many :authentication_methods, dependent: :delete_all
  has_many :signatures, dependent: :delete_all
  has_one :active_signature, -> { active }, class_name: "Signature"
  has_many :identities, dependent: :destroy
  has_many :verified_identities, -> { verified.order(:host, :username) }, class_name: "Identity"

  def sign!(version)
    with_lock do
      active = signatures.active.first
      return active if active&.pledge_version_id == version.id

      now = Time.current
      active&.update!(withdrawn_at: now)
      signature = signatures.build(pledge_version: version, signed_at: now)
      signature.public_id = active.public_id if active
      signature.save!
      signature
    end
  end

  def withdraw!
    with_lock do
      refresh_github_checks if signatures.active.update_all(withdrawn_at: Time.current).positive?
    end
  end

  def refresh_github_checks
    GithubCheck.refresh_for_authors(verified_identities.where(host: "github.com").pluck(:external_id))
  end

  # An account has one active signature, so the earlier of two stays active.
  def absorb!(other)
    transaction do
      kept, later = Signature.active.where(user_id: [id, other.id]).order(:signed_at, :id)
      if later
        later.update!(withdrawn_at: Time.current, merged_into_public_id: kept.public_id)
        Signature.where(user_id: later.user_id, merged_into_public_id: later.public_id)
                 .update_all(merged_into_public_id: kept.public_id)
      end
      [AuthenticationMethod, Identity, Signature].each { |records| records.where(user_id: other.id).update_all(user_id: id) }
      other.delete
      refresh_github_checks
    end
  end
end
