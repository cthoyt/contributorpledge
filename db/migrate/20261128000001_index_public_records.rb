class IndexPublicRecords < ActiveRecord::Migration[8.1]
  def change
    add_index :identities, "host, lower(username)", unique: true, where: "verified_at IS NOT NULL",
              name: "verified_forge_username"
    add_index :signatures, :id, where: "withdrawn_at IS NULL", name: "active_signatures_by_id"
    remove_index :signatures, :public_id, unique: true
    add_index :signatures, :public_id, unique: true, where: "withdrawn_at IS NULL"
    change_column_null :authentication_methods, :user_id, true
    add_index :authentication_methods, :expires_at, where: "user_id IS NULL"
  end
end
