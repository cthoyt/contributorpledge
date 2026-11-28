class PledgeVersion < ApplicationRecord
  VERSION_PATTERN = /#{SemanticRange::MAINVERSION}#{SemanticRange::PRERELEASE}?#{SemanticRange::BUILD}?/

  has_many :signatures
  attr_readonly :number, :text
  validates :number, format: { with: /\A#{VERSION_PATTERN}\z/ }, length: { maximum: SemanticRange::MAX_LENGTH }
  validates :text, presence: true

  def self.newest_first
    numbers = pluck(:number).sort do |a, b|
      SemanticRange.rcompare(a, b).nonzero? || b <=> a
    end
    in_order_of(:number, numbers)
  end

  def public_data
    { version: number, text: text }
  end

  def to_param
    number
  end
end
