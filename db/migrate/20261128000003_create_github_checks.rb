class CreateGithubChecks < ActiveRecord::Migration[8.1]
  def change
    create_table :github_checks do |t|
      t.bigint :installation_id, null: false
      t.bigint :repository_id, null: false
      t.integer :pull_number, null: false
      t.bigint :author_id, null: false
      t.string :head_sha
      t.bigint :run_id
      t.uuid :signature_public_id
      t.index %i[repository_id pull_number], unique: true
      t.index %i[installation_id repository_id]
      t.index :author_id
      t.index :run_id, unique: true
    end
  end
end
