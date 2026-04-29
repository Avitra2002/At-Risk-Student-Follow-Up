require "test_helper"

class StudentsControllerTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0)
    @course = Course.create!(name: "Web Technologies", duration_days: 84)
    @student = Student.create!(
      name: "Ava Lim", email: "ava@example.com", course: @course,
      enrolled_at: 30.days.ago, last_active_at: 15.days.ago,
      progress_percentage: 20, status: :active
    )
    @student.refresh_risk_snapshot!
  end

  teardown { travel_back }

  # --- Scenario 1: Triage Dashboard ---

  test "dashboard shows only at risk and high risk students" do
    # Ava is at risk — force her cached level to ensure she appears
    @student.update!(cached_risk_level: "High Risk")

    # Create a healthy student that should NOT appear
    healthy = Student.create!(
      name: "ZZZ Healthy Student", email: "healthy_zzz@example.com", course: @course,
      enrolled_at: 10.days.ago, last_active_at: 1.day.ago,
      progress_percentage: 80, status: :active
    )
    healthy.refresh_risk_snapshot!

    get root_path
    assert_response :success
    assert_includes response.body, "Ava Lim"
    assert_not_includes response.body, "ZZZ Healthy Student"
  end

  test "dashboard applies student search filter" do
    @student.update!(cached_risk_level: "High Risk")
    other_student = Student.create!(
      name: "Noah Ong", email: "noah@example.com", course: @course,
      enrolled_at: 30.days.ago, last_active_at: 15.days.ago,
      progress_percentage: 20, status: :active
    )
    other_student.refresh_risk_snapshot!

    get root_path(search: "Ava")

    assert_response :success
    assert_includes response.body, "Ava Lim"
    assert_not_includes response.body, "Noah Ong"
  end

  test "dashboard filters by course" do
    @student.update!(cached_risk_level: "High Risk")
    other_course = Course.create!(name: "Python", duration_days: 84)
    other_student = Student.create!(
      name: "Other Student", email: "other@example.com", course: other_course,
      enrolled_at: 30.days.ago, last_active_at: 15.days.ago,
      progress_percentage: 10, status: :active
    )
    other_student.refresh_risk_snapshot!

    get root_path(course_id: @course.id)

    assert_response :success
    assert_includes response.body, "Ava Lim"
    assert_not_includes response.body, "Other Student"
  end

  test "index applies student search filter" do
    Student.create!(
      name: "Noah Ong", email: "noah@example.com", course: @course,
      enrolled_at: 10.days.ago, last_active_at: 1.day.ago,
      progress_percentage: 45, status: :active
    )
    get students_path(search: "Ava")

    assert_response :success
    assert_includes response.body, "Ava Lim"
    assert_not_includes response.body, "Noah Ong"
  end

  test "index filters by course" do
    other_course = Course.create!(name: "Python", duration_days: 84)
    other_student = Student.create!(
      name: "Other Student", email: "other@example.com", course: other_course,
      enrolled_at: 30.days.ago, last_active_at: 15.days.ago,
      progress_percentage: 10, status: :active
    )
    other_student.refresh_risk_snapshot!

    get students_path(course_id: @course.id)
    assert_response :success
    assert_includes response.body, "Ava Lim"
    assert_not_includes response.body, "Other Student"
  end

  # --- Scenario 2: Student Detail ---

  test "show renders student detail page" do
    get student_path(@student)
    assert_response :success
    assert_includes response.body, "Ava Lim"
    assert_includes response.body, "Web Technologies"
  end

  # --- Scenario 3: Generate Analysis & Message ---

  test "generate insight stores internal analysis without creating a message" do
    mock_payload = {
      internal_summary: "Summary", risk_reasoning: "Reasoning",
      recommended_action: "Action", suggested_message: nil,
      recovery_plan: nil, generated_at: Time.current, stale: false
    }
    with_service_class_override(:generate_analysis, ->(_) { mock_payload }) do
      post generate_insight_student_path(@student)
    end

    assert_redirected_to student_path(@student)
    @student.reload
    assert_equal "Summary", @student.ai_insight.internal_summary
    assert_nil @student.ai_insight.suggested_message
  end

  test "generate message updates only the student facing message" do
    @student.create_ai_insight!(
      internal_summary: "Summary", risk_reasoning: "Reasoning",
      recommended_action: "Action", suggested_message: nil,
      recovery_plan: nil, generated_at: Time.current, stale: false
    )
    with_service_class_override(:generate_message, ->(*, **) { "Drafted message" }) do
      post generate_message_student_path(@student)
    end

    assert_redirected_to student_path(@student)
    assert_equal "Drafted message", @student.reload.ai_insight.suggested_message
  end

  # --- Scenario 3: Send & Log ---

  test "send and log stores intervention and shows delivery preview" do
    post log_intervention_student_path(@student), params: {
      action_type: "message_sent",
      notes: "Hi Ava, here is a short catch-up plan.",
      internal_note: "Sent AI-assisted follow-up message."
    }

    assert_redirected_to student_path(@student)
    follow_redirect!
    assert_includes response.body, "Simulated Student Delivery"
    assert_includes response.body, "Hi Ava, here is a short catch-up plan."

    intervention = @student.interventions.order(created_at: :desc).first
    assert_equal "message_sent", intervention.action_type
    assert_equal "Hi Ava, here is a short catch-up plan.", intervention.ai_message_used
    assert_equal "contacted", @student.reload.status
    assert_nil @student.risk_evaluated_at
  end

  test "send and log queues student outreach mailer" do
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      post log_intervention_student_path(@student), params: {
        action_type: "message_sent",
        notes: "Hi Ava, checking in on your progress."
      }
    end
  end

  # --- Scenario 4: Risk Clears After Intervention ---

  test "logging intervention clears risk snapshot" do
    post log_intervention_student_path(@student), params: {
      action_type: "message_sent",
      notes: "Check-in sent."
    }
    assert_nil @student.reload.risk_evaluated_at
  end

  private

  def with_service_class_override(method_name, replacement)
    singleton = AiInsightService.singleton_class
    original_method = singleton.instance_method(method_name)

    singleton.send(:define_method, method_name, replacement)
    yield
  ensure
    singleton.send(:define_method, method_name, original_method)
  end
end
