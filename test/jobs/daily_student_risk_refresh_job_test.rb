require "test_helper"

class DailyStudentRiskRefreshJobTest < ActiveJob::TestCase
  include ActiveSupport::Testing::TimeHelpers
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 4, 29, 5, 0, 0)
    clear_enqueued_jobs
  end

  teardown do
    clear_enqueued_jobs
    ActionMailer::Base.deliveries.clear
    travel_back
  end

  # --- Scenario 7: Admin Digest Only for High Risk ---

  test "daily refresh enqueues admin digest when high risk students need review" do
    course = Course.create!(name: "Web Technologies", duration_days: 84)
    Student.create!(
      name: "High Risk Student", email: "high@example.com", course: course,
      enrolled_at: 80.days.ago, last_active_at: nil,
      progress_percentage: 5, status: :active
    )

    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      DailyStudentRiskRefreshJob.perform_now
    end
  end

  test "daily refresh does not send digest when no high risk students exist" do
    course = Course.create!(name: "Easy Course", duration_days: 84)
    Student.create!(
      name: "Healthy Student", email: "healthy@example.com", course: course,
      enrolled_at: 10.days.ago, last_active_at: 1.day.ago,
      progress_percentage: 80, status: :active
    )

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      DailyStudentRiskRefreshJob.perform_now
    end
  end

  test "daily refresh caches risk snapshots for all active students" do
    course = Course.create!(name: "Data Analysis", duration_days: 120)
    student = Student.create!(
      name: "Ava Lim", email: "ava@example.com", course: course,
      enrolled_at: 30.days.ago, last_active_at: 15.days.ago,
      progress_percentage: 20, status: :active
    )

    DailyStudentRiskRefreshJob.perform_now
    assert student.reload.risk_evaluated_at.present?
  end

  test "daily refresh skips completed and dropped students" do
    course = Course.create!(name: "Intro Computing", duration_days: 100)
    completed = Student.create!(
      name: "Done", email: "done@example.com", course: course,
      enrolled_at: 90.days.ago, last_active_at: 5.days.ago,
      progress_percentage: 100, status: :completed
    )

    DailyStudentRiskRefreshJob.perform_now
    assert_nil completed.reload.risk_evaluated_at
  end
end
