class CreatePledgeRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.timestamps
    end

    create_table :authentication_methods do |t|
      t.references :user, null: false, foreign_key: true
      t.string :provider, null: false
      t.string :identifier, null: false
      t.string :token_digest
      t.datetime :expires_at
      t.timestamps
      t.index [:provider, :identifier], unique: true
      t.index :token_digest, unique: true
    end

    create_table :identities do |t|
      t.references :user, null: false, foreign_key: true
      t.string :host, null: false
      t.string :username, null: false
      t.string :external_id
      t.datetime :verified_at
      t.string :challenge
      t.datetime :expires_at
      t.timestamps
      t.index [:host, :external_id], unique: true
    end

    create_table :pledge_versions do |t|
      t.string :number, null: false, index: { unique: true }
      t.text :text, null: false
      t.timestamps
    end

    create_table :signatures do |t|
      t.references :user, null: false, foreign_key: true
      t.references :pledge_version, null: false, foreign_key: true
      t.datetime :signed_at, null: false
      t.datetime :withdrawn_at
      t.uuid :public_id, null: false, default: -> { "gen_random_uuid()" }, index: { unique: true }
      t.index :user_id, unique: true, where: "withdrawn_at IS NULL", name: "one_active_signature_per_user"
    end
  end
end
