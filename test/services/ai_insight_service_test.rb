require "test_helper"

class AiInsightServiceTest < ActiveSupport::TestCase
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 4, 29, 12, 0, 0)
  end

  teardown do
    travel_back
  end

  test "recovery plan is nil for non study plan interventions" do
    student = build_near_completion_student
    raw_response = <<~TEXT
      INTERNAL_SUMMARY: Summary
      RISK_REASONING: Reasoning
      RECOMMENDED_ACTION: Action
      RECOVERY_PLAN: Week 1: Something | Week 2: Something else
    TEXT

    payload = with_ollama_response(raw_response) do
      AiInsightService.generate_analysis(student)
    end

    assert_nil payload[:recovery_plan]
  end

  test "recovery plan is present for check in plus study plan interventions" do
    student = build_mid_course_disengagement_student
    raw_response = <<~TEXT
      INTERNAL_SUMMARY: Summary
      RISK_REASONING: Reasoning
      RECOMMENDED_ACTION: Send a check-in and a plan
      RECOVERY_PLAN: Week 1: Restart module 5 | Week 2: Finish module 6
    TEXT

    payload = with_ollama_response(raw_response) do
      AiInsightService.generate_analysis(student)
    end

    assert_equal "Week 1: Restart module 5 | Week 2: Finish module 6", payload[:recovery_plan]
  end

  test "analysis strips stray markdown formatting from ai response" do
    student = build_mid_course_disengagement_student
    raw_response = <<~TEXT
      INTERNAL_SUMMARY: ** Angela is behind pace and inactive. **
      RISK_REASONING: ** Angela's high risk status is due to her significant behind schedule progress and prolonged inactivity. The recommended intervention is appropriate. **
      RECOMMENDED_ACTION: ** Reach out to Angela with a personalized email offering support. **
      RECOVERY_PLAN: ** Week 1: Review completed lessons
      Week 2: Tackle IP Addressing and Subnetting
      Week 3: Complete DNS and DHCP if pace is maintained. **
    TEXT

    payload = with_ollama_response(raw_response) do
      AiInsightService.generate_analysis(student)
    end

    assert_equal "Angela is behind pace and inactive.", payload[:internal_summary]
    assert_equal "Angela's high risk status is due to her significant behind schedule progress and prolonged inactivity. The recommended intervention is appropriate.", payload[:risk_reasoning]
    assert_equal "Reach out to Angela with a personalized email offering support.", payload[:recommended_action]
    assert_equal "Week 1: Review completed lessons\nWeek 2: Tackle IP Addressing and Subnetting\nWeek 3: Complete DNS and DHCP if pace is maintained.", payload[:recovery_plan]
  end

  test "fallback payload returns valid structure when ollama is unavailable" do
    student = build_general_disengagement_student

    payload = with_ollama_error do
      AiInsightService.generate_analysis(student)
    end

    assert_equal [:generated_at, :internal_summary, :recommended_action, :recovery_plan, :risk_reasoning, :stale, :suggested_message], payload.keys.sort
    assert payload[:internal_summary].present?
    assert payload[:risk_reasoning].present?
    assert payload[:recommended_action].present?
    assert_nil payload[:suggested_message]
    assert_in_delta Time.current.to_f, payload[:generated_at].to_f, 1
    assert_equal false, payload[:stale]
  end

  private

  def with_ollama_response(raw_response)
    fake_client = Object.new
    fake_client.define_singleton_method(:generate) do |_args|
      [{ "response" => raw_response }]
    end

    with_ollama_client(fake_client) do
      yield
    end
  end

  def with_ollama_error
    fake_client = Object.new
    fake_client.define_singleton_method(:generate) do |_args|
      raise StandardError, "Ollama unavailable"
    end

    with_ollama_client(fake_client) do
      yield
    end
  end

  def with_ollama_client(fake_client)
    singleton = class << Ollama; self; end
    original_new = Ollama.method(:new) if Ollama.respond_to?(:new)

    singleton.send(:define_method, :new) do |*|
      fake_client
    end

    yield
  ensure
    if original_new
      singleton.send(:define_method, :new, original_new)
    else
      singleton.send(:remove_method, :new)
    end
  end

  def build_mid_course_disengagement_student
    course = Course.create!(name: "Data Analysis", duration_days: 120)
    student = Student.create!(
      name: "Leo Park",
      email: "leo.service@example.com",
      course: course,
      enrolled_at: 60.days.ago,
      last_active_at: 35.days.ago,
      progress_percentage: 30,
      status: :active
    )
    12.times { student.activity_logs.create!(activity_type: :login, created_at: 55.days.ago) }
    student
  end

  def build_near_completion_student
    course = Course.create!(name: "Python", duration_days: 100)
    Student.create!(
      name: "Finn Ho",
      email: "finn.service@example.com",
      course: course,
      enrolled_at: 93.days.ago,
      last_active_at: 20.days.ago,
      progress_percentage: 85,
      status: :active
    )
  end

  def build_general_disengagement_student
    course = Course.create!(name: "Data Analysis", duration_days: 100)
    Student.create!(
      name: "Fallback Student",
      email: "fallback@example.com",
      course: course,
      enrolled_at: 100.days.ago,
      last_active_at: 35.days.ago,
      progress_percentage: 69,
      status: :active
    )
  end
end
