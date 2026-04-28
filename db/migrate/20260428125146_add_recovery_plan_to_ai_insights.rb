class AddRecoveryPlanToAiInsights < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_insights, :recovery_plan, :text
  end
end
