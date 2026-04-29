class AddRiskSnapshotFieldsToStudents < ActiveRecord::Migration[8.1]
  def change
    add_column :students, :cached_risk_score, :integer
    add_column :students, :cached_risk_level, :string
    add_column :students, :cached_risk_type, :string
    add_column :students, :cached_recommended_intervention, :string
    add_column :students, :cached_risk_reasons, :jsonb, default: [], null: false
    add_column :students, :cached_behaviour_pattern, :string
    add_column :students, :risk_evaluated_at, :datetime
  end
end
