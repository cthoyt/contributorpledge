# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_11_28_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "authentication_methods", force: :cascade do |t|
    t.bigint "user_id"
    t.string "provider", null: false
    t.string "identifier", null: false
    t.string "token_digest"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_authentication_methods_on_expires_at", where: "(user_id IS NULL)"
    t.index ["provider", "identifier"], name: "index_authentication_methods_on_provider_and_identifier", unique: true
    t.index ["token_digest"], name: "index_authentication_methods_on_token_digest", unique: true
    t.index ["user_id"], name: "index_authentication_methods_on_user_id"
  end

  create_table "identities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "host", null: false
    t.string "username", null: false
    t.string "external_id"
    t.datetime "verified_at"
    t.string "challenge"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "host, lower((username)::text)", name: "verified_forge_username", unique: true, where: "(verified_at IS NOT NULL)"
    t.index ["host", "external_id"], name: "index_identities_on_host_and_external_id", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "pledge_versions", force: :cascade do |t|
    t.string "number", null: false
    t.text "text", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["number"], name: "index_pledge_versions_on_number", unique: true
  end

  create_table "signatures", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "pledge_version_id", null: false
    t.datetime "signed_at", null: false
    t.datetime "withdrawn_at"
    t.uuid "public_id", default: -> { "gen_random_uuid()" }, null: false
    t.index ["id"], name: "active_signatures_by_id", where: "(withdrawn_at IS NULL)"
    t.index ["pledge_version_id"], name: "index_signatures_on_pledge_version_id"
    t.index ["public_id"], name: "index_signatures_on_public_id", unique: true, where: "(withdrawn_at IS NULL)"
    t.index ["user_id"], name: "index_signatures_on_user_id"
    t.index ["user_id"], name: "one_active_signature_per_user", unique: true, where: "(withdrawn_at IS NULL)"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  add_foreign_key "authentication_methods", "users"
  add_foreign_key "identities", "users"
  add_foreign_key "signatures", "pledge_versions"
  add_foreign_key "signatures", "users"
end
