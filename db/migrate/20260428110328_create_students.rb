class CreateStudents < ActiveRecord::Migration[8.1]
  def change
    create_table :students do |t|
      t.string :name
      t.string :email
      t.references :course, null: false, foreign_key: true
      t.datetime :enrolled_at
      t.datetime :last_active_at
      t.float :progress_percentage
      t.integer :status

      t.timestamps
    end
  end
end
