# © 2026 aiaiaiai · aiaiaiai.org

class CreateSignalPublications < ActiveRecord::Migration[8.1]
  def change
    create_table :profile_permissions, id: :uuid, default: -> { "gen_random_uuid()" } do |table|
      table.string :product, null: false, limit: 64
      table.string :provider, null: false, limit: 32
      table.string :app_id, null: false, limit: 32
      table.string :account_id, null: false, limit: 32
      table.string :subject, null: false, limit: 128
      table.string :username, null: false, limit: 64
      table.boolean :allowed, null: false
      table.bigint :revision, null: false
      table.timestamps null: false
      table.index %i[product provider app_id account_id], unique: true, name: "index_profile_permissions_on_product_and_profile"
    end

    create_table :publication_rules, id: :uuid, default: -> { "gen_random_uuid()" } do |table|
      table.references :service_principal, null: false, type: :uuid, index: false, foreign_key: {on_delete: :cascade}
      table.string :artifact_kind, null: false, limit: 128
      table.string :presentation_kind, null: false, limit: 128
      table.string :metric, null: false, limit: 64
      table.string :above, null: false, limit: 32
      table.string :locale, null: false, limit: 32
      table.integer :daily_limit, null: false
      table.string :provider, null: false, limit: 32
      table.string :app_id, null: false, limit: 32
      table.string :account_id, null: false, limit: 32
      table.string :permission_subject, limit: 128
      table.datetime :enabled_at
      table.timestamps null: false
      table.index %i[service_principal_id artifact_kind provider app_id account_id],
        unique: true, name: "index_publication_rules_on_client_kind_and_profile"
      table.check_constraint "(enabled_at IS NULL) = (permission_subject IS NULL)", name: "publication_rules_enabled_check"
      table.check_constraint "daily_limit BETWEEN 1 AND 50", name: "publication_rules_daily_limit_check"
    end

    create_table :signal_publications, id: :uuid, default: -> { "gen_random_uuid()" } do |table|
      table.references :publication_rule, null: false, type: :uuid, index: false, foreign_key: {on_delete: :restrict}
      table.string :artifact_id, null: false, limit: 200
      table.string :status, null: false, limit: 32
      table.datetime :claimed_at, null: false
      table.text :external_id
      table.text :external_url
      table.text :error_code
      table.timestamps null: false
      table.index %i[publication_rule_id artifact_id], unique: true
      table.check_constraint "status IN ('publishing', 'published', 'failed', 'outcome_unknown')",
        name: "signal_publications_status_check"
    end
  end
end
