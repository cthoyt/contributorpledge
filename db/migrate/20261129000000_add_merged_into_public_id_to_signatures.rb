class AddMergedIntoPublicIdToSignatures < ActiveRecord::Migration[8.1]
  def change
    add_column :signatures, :merged_into_public_id, :uuid
    add_index :signatures, :public_id, unique: true, where: "merged_into_public_id IS NOT NULL",
              name: "merged_signatures_by_public_id"
  end
end
