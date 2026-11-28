class Signature < ApplicationRecord
  belongs_to :user
  belongs_to :pledge_version
  scope :active, -> { where(withdrawn_at: nil) }
  after_create { user.refresh_github_checks }

  def self.page(number)
    ids = active.select(:id).order(id: :desc).offset((number - 1) * 50).limit(51)
    where(id: ids).order(id: :desc)
  end

  def self.replacement_for(public_id)
    merged = where(public_id: public_id).where.not(merged_into_public_id: nil)
    active.find_by(public_id: merged.select(:merged_into_public_id))
  end

  def to_param
    public_id
  end

  def public_data
    { id: public_id, pledge_version: pledge_version.number, signed_at: signed_at,
      identities: user.verified_identities.map(&:public_data) }
  end
end
