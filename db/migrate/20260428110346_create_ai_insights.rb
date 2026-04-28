class CreateAiInsights < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_insights do |t|
      t.references :student, null: false, foreign_key: true
      t.text :internal_summary
      t.text :risk_reasoning
      t.text :recommended_action
      t.text :suggested_message
      t.datetime :generated_at
      t.boolean :stale

      t.timestamps
    end
  end
end
