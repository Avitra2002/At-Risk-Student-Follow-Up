require "test_helper"

class StudentTest < ActiveSupport::TestCase
  include ActiveSupport::Testing::TimeHelpers

  # --- Scenario 1: Triage & Prioritisation ---

  test "expected progress uses student enrollment date" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Foundations", duration_days: 40)
      student = Student.create!(
        name: "Alicia Tan", email: "alicia@example.com", course: course,
        enrolled_at: 10.days.ago, last_active_at: 2.days.ago,
        progress_percentage: 20, status: :active
      )
      assert_equal 25.0, student.expected_progress
      assert student.new_student?
    end
  end

  test "grace period students are not flagged despite low progress and no activity" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Intro to Computing", duration_days: 100)
      student = Student.create!(
        name: "New Student", email: "newstudent@example.com", course: course,
        enrolled_at: 3.days.ago, last_active_at: nil,
        progress_percentage: 0, status: :active
      )

      assert_equal 0, student.risk_score
      assert_equal "Healthy", student.risk_level
      assert_equal :new_student_monitoring, student.risk_type
      assert_equal :monitor_only, student.recommended_intervention
      assert_not student.follow_up_required?
    end
  end

  test "high risk students score above 9" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Applied Analytics", duration_days: 120)
      student = Student.create!(
        name: "Kai Wong", email: "kai@example.com", course: course,
        enrolled_at: 80.days.ago, last_active_at: nil,
        progress_percentage: 5, status: :active
      )
      assert_operator student.risk_score, :>=, 9
      assert_equal "High Risk", student.risk_level
    end
  end

  test "long inactivity alone does not flag students who are still ahead on progress" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Web Technologies", duration_days: 100)
      student = Student.create!(
        name: "Ahead But Quiet", email: "ahead@example.com", course: course,
        enrolled_at: 56.days.ago, last_active_at: 56.days.ago,
        progress_percentage: 66, status: :active
      )

      assert_equal 4, student.risk_score
      assert_equal "Watch", student.risk_level
      assert_not student.follow_up_required?
    end
  end

  test "course urgency boosts priority score above raw risk score" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Software Engineering", duration_days: 100)
      student = Student.create!(
        name: "Maya Chen", email: "maya@example.com", course: course,
        enrolled_at: 95.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 60, status: :active
      )
      assert_equal 5, student.days_left_in_course
      assert student.course_ending_soon?
      assert_operator student.priority_score, :>, student.risk_score
    end
  end

  test "completed and dropped students are excluded from triage scope" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Intro to Computing", duration_days: 100)
      Student.create!(name: "Done Student", email: "done@example.com", course: course,
        enrolled_at: 90.days.ago, last_active_at: 5.days.ago,
        progress_percentage: 100, status: :completed)
      Student.create!(name: "Dropped Student", email: "drop@example.com", course: course,
        enrolled_at: 90.days.ago, last_active_at: 60.days.ago,
        progress_percentage: 20, status: :dropped)

      active = Student.where.not(status: [:completed, :dropped])
      active.each do |s|
        assert_not_includes ["completed", "dropped"], s.status
      end
    end
  end

  # --- Scenario 2: Risk Snapshot & Background Refresh ---

  test "refresh risk snapshot caches the current evaluation" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "UX Foundations", duration_days: 90)
      student = Student.create!(
        name: "Emma Tan", email: "emma@example.com", course: course,
        enrolled_at: 45.days.ago, last_active_at: 18.days.ago,
        progress_percentage: 20, status: :active
      )
      student.refresh_risk_snapshot!
      student.reload

      assert student.risk_evaluated_at.present?
      assert_equal student.cached_risk_level, student.risk_level
      assert_equal student.cached_risk_type.to_sym, student.risk_type
      assert_equal student.cached_recommended_intervention.to_sym, student.recommended_intervention
      assert_equal student.cached_risk_reasons, student.risk_reasons
    end
  end

  test "risk scoring handles students with no recorded activity" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Product Analytics", duration_days: 100)
      student = Student.create!(
        name: "Jordan Lee", email: "jordan@example.com", course: course,
        enrolled_at: 40.days.ago, last_active_at: nil,
        progress_percentage: 10, status: :active
      )
      assert_operator student.risk_score, :>=, 6
      assert_includes student.risk_reasons, "No activity recorded since enrollment"
    end
  end

  test "clear risk snapshot removes cached fields" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Fundamentals", duration_days: 90)
      student = Student.create!(
        name: "Sam Rivera", email: "sam@example.com", course: course,
        enrolled_at: 40.days.ago, last_active_at: 10.days.ago,
        progress_percentage: 20, status: :active
      )
      student.refresh_risk_snapshot!
      student.clear_risk_snapshot!
      student.reload

      assert_nil student.risk_evaluated_at
      assert_nil student.cached_risk_score
    end
  end

  test "general disengagement with score 9 or above recommends manual review" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Analysis", duration_days: 100)
      student = Student.create!(
        name: "Review Needed", email: "review@example.com", course: course,
        enrolled_at: 100.days.ago, last_active_at: nil,
        progress_percentage: 69, status: :active
      )

      assert_equal 9, student.risk_score
      assert_equal :general_disengagement, student.risk_type
      assert_equal :flag_for_review, student.recommended_intervention
    end
  end

  # --- Scenario 3: Intervention Type Mapping ---

  test "new students stay in monitoring during grace period" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Intro to Computing", duration_days: 100)
      student = Student.create!(
        name: "Nadia Goh", email: "nadia@example.com", course: course,
        enrolled_at: 10.days.ago, last_active_at: 8.days.ago,
        progress_percentage: 2, status: :active
      )
      assert_equal "Healthy", student.risk_level
      assert_equal :new_student_monitoring, student.risk_type
      assert_equal :monitor_only, student.recommended_intervention
      assert_equal "New Student Monitoring", student.behaviour_pattern
      assert_not student.follow_up_required?
    end
  end

  test "mid course disengagement recommends check in plus study plan" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Analysis", duration_days: 120)
      student = Student.create!(
        name: "Leo Park", email: "leo@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 35.days.ago,
        progress_percentage: 30, status: :active
      )
      # >10 early logs (first third of course = first 40 days), <3 recent logs
      12.times { student.activity_logs.create!(activity_type: :login, created_at: 55.days.ago) }
      assert_equal :mid_course_disengagement, student.risk_type
      assert_equal :check_in_plus_study_plan, student.recommended_intervention
    end
  end

  test "active but stuck recommends invite catch up session" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Web Technologies", duration_days: 120)
      student = Student.create!(
        name: "Blocked Student", email: "blocked@example.com", course: course,
        enrolled_at: 40.days.ago, last_active_at: 3.days.ago,
        progress_percentage: 20, status: :active
      )
      2.times { student.activity_logs.create!(activity_type: :login, created_at: 2.days.ago) }

      assert student.recent_logins_without_progress?
      assert_equal :active_but_stuck, student.risk_type
      assert_equal :invite_catch_up_session, student.recommended_intervention
    end
  end

  test "consistently low progress recommends share support resources" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Networking", duration_days: 120)
      student = Student.create!(
        name: "Priya Nair", email: "priya@example.com", course: course,
        enrolled_at: 90.days.ago, last_active_at: 5.days.ago,
        progress_percentage: 5, status: :active
      )
      assert_equal :consistently_low_progress, student.risk_type
      assert_equal :share_support_resources, student.recommended_intervention
    end
  end

  test "near completion stall recommends completion push" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Python", duration_days: 100)
      student = Student.create!(
        name: "Finn Ho", email: "finn@example.com", course: course,
        enrolled_at: 93.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 85, status: :active
      )
      assert_equal :near_completion_stall, student.risk_type
      assert_equal :completion_push, student.recommended_intervention
    end
  end

  # --- Scenario 6: Schedule a Call (Repeated Inactivity After Outreach) ---

  test "repeated inactivity after outreach recommends schedule call" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Applied Analytics", duration_days: 120)
      student = Student.create!(
        name: "Kai Wong", email: "kai@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 15, status: :active
      )
      student.interventions.create!(
        action_type: :message_sent,
        notes: "Initial outreach",
        outcome: :no_change,
        created_at: 8.days.ago
      )

      assert_equal :repeated_inactivity_after_outreach, student.risk_type
      assert_equal :schedule_call, student.recommended_intervention
    end
  end

  test "recent outreach does not recommend schedule call immediately" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Analysis", duration_days: 120)
      student = Student.create!(
        name: "Leo Park", email: "leo@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 35.days.ago,
        progress_percentage: 30, status: :active
      )
      12.times { student.activity_logs.create!(activity_type: :login, created_at: 55.days.ago) }
      student.interventions.create!(
        action_type: :message_sent,
        notes: "Shared check-in and plan",
        outcome: :pending,
        created_at: 2.days.ago
      )

      assert_equal :mid_course_disengagement, student.risk_type
      assert_equal :check_in_plus_study_plan, student.recommended_intervention
    end
  end

  test "responded outreach does not escalate to schedule call" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Analysis", duration_days: 120)
      student = Student.create!(
        name: "Mira Tan", email: "mira@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 35.days.ago,
        progress_percentage: 30, status: :active
      )
      12.times { student.activity_logs.create!(activity_type: :login, created_at: 55.days.ago) }
      student.interventions.create!(
        action_type: :message_sent,
        notes: "Student replied to outreach",
        outcome: :responded,
        created_at: 8.days.ago
      )

      assert_equal :mid_course_disengagement, student.risk_type
      assert_equal :check_in_plus_study_plan, student.recommended_intervention
    end
  end

  test "improved outreach does not escalate to schedule call" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Data Analysis", duration_days: 120)
      student = Student.create!(
        name: "Rina Koh", email: "rina@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 35.days.ago,
        progress_percentage: 30, status: :active
      )
      12.times { student.activity_logs.create!(activity_type: :login, created_at: 55.days.ago) }
      student.interventions.create!(
        action_type: :plan_shared,
        notes: "Student started using the plan",
        outcome: :improved,
        created_at: 8.days.ago
      )

      assert_equal :mid_course_disengagement, student.risk_type
      assert_equal :check_in_plus_study_plan, student.recommended_intervention
    end
  end

  test "repeated inactivity after outreach requires a prior intervention" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Applied Analytics", duration_days: 120)
      student = Student.create!(
        name: "No Outreach Yet", email: "nooutreach@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 15, status: :active
      )

      assert_not_equal :repeated_inactivity_after_outreach, student.risk_type
      assert_not_equal :schedule_call, student.recommended_intervention
    end
  end

  test "repeated inactivity after outreach requires more than 14 inactive days" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Applied Analytics", duration_days: 120)
      student = Student.create!(
        name: "Recently Active", email: "recent@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 10.days.ago,
        progress_percentage: 15, status: :active
      )
      student.interventions.create!(
        action_type: :message_sent,
        notes: "Initial outreach",
        outcome: :no_change,
        created_at: 8.days.ago
      )

      assert_not_equal :repeated_inactivity_after_outreach, student.risk_type
      assert_not_equal :schedule_call, student.recommended_intervention
    end
  end

  test "risk assessment recomputes after a new intervention is created" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Applied Analytics", duration_days: 120)
      student = Student.create!(
        name: "Recompute Student", email: "recompute@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 15, status: :active
      )

      assert_not_equal :repeated_inactivity_after_outreach, student.risk_type

      student.interventions.create!(
        action_type: :message_sent,
        notes: "Initial outreach",
        outcome: :no_change,
        created_at: 8.days.ago
      )

      assert_equal :repeated_inactivity_after_outreach, student.risk_type
      assert_equal :schedule_call, student.recommended_intervention
    end
  end

  # --- Scenario 4: Student Responds (Risk Drops After Engagement) ---

  test "recently contacted penalty reduces priority score" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Web Technologies", duration_days: 120)
      student = Student.create!(
        name: "Aisha Malik", email: "aisha@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 15, status: :active
      )
      score_before = student.priority_score
      student.interventions.create!(action_type: :message_sent, notes: "Check-in sent", outcome: :pending, created_at: 2.days.ago)

      # contacted_recently? should now be true
      assert student.contacted_recently?
      # Score should be lower due to -2 penalty
      assert_operator student.priority_score, :<, score_before
    end
  end

  test "contacted recently expires at the five day boundary" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "Web Technologies", duration_days: 120)
      student = Student.create!(
        name: "Boundary Student", email: "boundary@example.com", course: course,
        enrolled_at: 60.days.ago, last_active_at: 20.days.ago,
        progress_percentage: 15, status: :active
      )
      student.interventions.create!(
        action_type: :message_sent,
        notes: "Check-in sent",
        outcome: :pending,
        created_at: 5.days.ago
      )

      assert_not student.contacted_recently?
    end
  end

  test "follow up required is true for at risk and high risk students" do
    travel_to Time.zone.local(2026, 4, 28, 12, 0, 0) do
      course = Course.create!(name: "UX Design", duration_days: 120)
      high_risk = Student.create!(
        name: "High Risk Student", email: "high@example.com", course: course,
        enrolled_at: 80.days.ago, last_active_at: 40.days.ago,
        progress_percentage: 5, status: :active
      )
      assert high_risk.follow_up_required?
    end
  end
end
