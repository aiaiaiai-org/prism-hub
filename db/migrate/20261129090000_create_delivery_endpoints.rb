# © 2026 aiaiaiai · aiaiaiai.org

class CreateDeliveryEndpoints < ActiveRecord::Migration[8.1]
  def change
    create_table :delivery_endpoints, id: :uuid, default: -> { "gen_random_uuid()" } do |table|
      table.references :service_principal,
        null: false,
        type: :uuid,
        index: {unique: true},
        foreign_key: {on_delete: :cascade}
      table.string :origin, null: false, limit: 255
      table.string :path_prefix, null: false, limit: 200, default: ""
      table.text :secret_ciphertext, null: false
      table.timestamps null: false
    end

    add_check_constraint :delivery_endpoints,
      "origin ~ '^https://[a-z0-9.-]+(:[0-9]{1,5})?$'",
      name: "delivery_endpoints_origin_check"
    add_check_constraint :delivery_endpoints,
      "path_prefix ~ '^(/[A-Za-z0-9_-]+)*$'",
      name: "delivery_endpoints_path_prefix_check"
  end
end
