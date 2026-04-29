require "test_helper"

class OperationsMailerTest < ActionMailer::TestCase
  test "admin digest email contains student name, course, and review link" do
    review_item = {
      student_id: 42,
      name: "Ava Lim",
      course: "Web Technologies",
      risk_level: "High Risk",
      risk_type: :general_disengagement,
      recommended_intervention: :flag_for_review
    }

    email = OperationsMailer.daily_risk_digest(
      review_items: [review_item],
      refreshed_at: Time.zone.local(2026, 4, 29, 5, 0, 0)
    )

    assert_equal ["ops@example.com"], email.to
    assert_includes email.subject, "Daily at-risk student review digest"
    assert_includes email.html_part.body.encoded, "Ava Lim"
    assert_includes email.html_part.body.encoded, "Web Technologies"
    assert_includes email.html_part.body.encoded, "http://localhost:3000/students/42"
    assert_includes email.text_part.body.encoded, "Ava Lim"
    assert_includes email.text_part.body.encoded, "Web Technologies"
    assert_includes email.text_part.body.encoded, "http://localhost:3000/students/42"
  end
end
