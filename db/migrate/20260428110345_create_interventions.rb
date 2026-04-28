class CreateInterventions < ActiveRecord::Migration[8.1]
  def change
    create_table :interventions do |t|
      t.references :student, null: false, foreign_key: true
      t.integer :action_type
      t.text :notes
      t.text :ai_message_used
      t.integer :outcome

      t.timestamps
    end
  end
end
