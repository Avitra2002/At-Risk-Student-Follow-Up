require "test_helper"

class StudentOutreachMailerTest < ActionMailer::TestCase
  test "student outreach email contains the message body and student email" do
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

    email = StudentOutreachMailer.follow_up_message(
      student: student,
      message_body: "Hi Sarah, here is a short catch-up plan."
    )

    assert_equal ["sarah@example.com"], email.to
    assert_includes email.subject, "Support for your progress in Data Analysis"
    assert_includes email.html_part.body.encoded, "Hi Sarah, here is a short catch-up plan."
    assert_includes email.text_part.body.encoded, "Hi Sarah, here is a short catch-up plan."
  end
end
