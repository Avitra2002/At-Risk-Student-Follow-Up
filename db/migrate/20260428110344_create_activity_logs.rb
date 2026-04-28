class CreateActivityLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :activity_logs do |t|
      t.references :student, null: false, foreign_key: true
      t.integer :activity_type
      t.jsonb :metadata

      t.timestamps
    end
  end
end
