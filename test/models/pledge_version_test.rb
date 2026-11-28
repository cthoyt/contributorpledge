require "test_helper"

class PledgeVersionTest < ActiveSupport::TestCase
  test "requires a complete document and a SemVer identifier" do
    %w[1 1.0 01.0.0 v1.0.0 1.0.0-01 1.0.0+].each do |number|
      assert_not PledgeVersion.new(number: number, text: "Pledge").valid?, number
    end
    assert_not PledgeVersion.new(number: "1.0.0", text: " ").valid?
    assert PledgeVersion.new(number: "1.0.0-alpha.1+build.01", text: "Pledge").valid?
  end

  test "reseeding updates an unsigned edition" do
    Rails.application.load_seed
    edition = PledgeVersion.find_by!(number: "1.0.0")
    assert_raises(ActiveRecord::ReadonlyAttributeError) { edition.update!(text: "Changed") }
    PledgeVersion.where(id: edition.id).update_all(text: "Old text")
    Rails.application.load_seed
    assert_equal Rails.root.join("pledges/1.0.0.md").read, edition.reload.text
  end

  test "reseeding rejects edits to a signed edition unless forced" do
    Rails.application.load_seed
    edition = PledgeVersion.find_by!(number: "1.0.0")
    User.create!.sign!(edition)
    PledgeVersion.where(id: edition.id).update_all(text: "Signed text")
    error = assert_raises(RuntimeError) { Rails.application.load_seed }
    assert_match(/Signed pledge 1\.0\.0 has changed/, error.message)
    assert_equal "Signed text", edition.reload.text

    ENV["FORCE"] = "1"
    Rails.application.load_seed
    assert_equal Rails.root.join("pledges/1.0.0.md").read, edition.reload.text
  ensure
    ENV.delete("FORCE")
  end
end
