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

ActiveRecord::Schema[8.1].define(version: 2026_04_28_233000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "activity_logs", force: :cascade do |t|
    t.integer "activity_type"
    t.datetime "created_at", null: false
    t.jsonb "metadata"
    t.bigint "student_id", null: false
    t.datetime "updated_at", null: false
    t.index ["student_id"], name: "index_activity_logs_on_student_id"
  end

  create_table "ai_insights", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "generated_at"
    t.text "internal_summary"
    t.text "recommended_action"
    t.text "recovery_plan"
    t.text "risk_reasoning"
    t.boolean "stale"
    t.bigint "student_id", null: false
    t.text "suggested_message"
    t.datetime "updated_at", null: false
    t.index ["student_id"], name: "index_ai_insights_on_student_id"
  end

  create_table "courses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "duration_days"
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "interventions", force: :cascade do |t|
    t.integer "action_type"
    t.text "ai_message_used"
    t.datetime "created_at", null: false
    t.text "notes"
    t.integer "outcome"
    t.bigint "student_id", null: false
    t.datetime "updated_at", null: false
    t.index ["student_id"], name: "index_interventions_on_student_id"
  end

  create_table "lessons", force: :cascade do |t|
    t.bigint "course_id", null: false
    t.datetime "created_at", null: false
    t.integer "position"
    t.string "title"
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_lessons_on_course_id"
  end

  create_table "students", force: :cascade do |t|
    t.string "cached_behaviour_pattern"
    t.string "cached_recommended_intervention"
    t.string "cached_risk_level"
    t.jsonb "cached_risk_reasons", default: [], null: false
    t.integer "cached_risk_score"
    t.string "cached_risk_type"
    t.bigint "course_id", null: false
    t.datetime "created_at", null: false
    t.string "email"
    t.datetime "enrolled_at"
    t.datetime "last_active_at"
    t.string "name"
    t.float "progress_percentage"
    t.datetime "risk_evaluated_at"
    t.integer "status"
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_students_on_course_id"
  end

  add_foreign_key "activity_logs", "students"
  add_foreign_key "ai_insights", "students"
  add_foreign_key "interventions", "students"
  add_foreign_key "lessons", "courses"
  add_foreign_key "students", "courses"
end
