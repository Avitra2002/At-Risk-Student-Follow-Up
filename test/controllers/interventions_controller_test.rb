require "test_helper"

class InterventionsControllerTest < ActionDispatch::IntegrationTest
  test "index shows effectiveness summary by action type" do
    course = Course.create!(name: "Data Analysis", duration_days: 84)
    student = Student.create!(
      name: "Sarah Lim",
      email: "sarah@example.com",
      course: course,
      enrolled_at: 30.days.ago,
      last_active_at: 10.days.ago,
      progress_percentage: 35,
      status: :active
    )

    Intervention.create!(student: student, action_type: :message_sent, outcome: :responded, notes: "Reached out by email")
    Intervention.create!(student: student, action_type: :message_sent, outcome: :improved, notes: "Follow-up email")
    Intervention.create!(student: student, action_type: :call_scheduled, outcome: :pending, notes: "Booked call")

    get interventions_path

    assert_response :success
    assert_includes response.body, "Intervention Effectiveness"
    assert_includes response.body, "Message sent"
    assert_includes response.body, "Call scheduled"
    assert_includes response.body, "50%"
  end
end
