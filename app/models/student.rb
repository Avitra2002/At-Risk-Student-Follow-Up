class Student < ApplicationRecord
  INTERVENTION_LABELS = {
    monitor_only: "Monitor During Grace Period",
    onboarding_support: "Onboarding Support",
    check_in_plus_study_plan: "Check-In + Study Plan",
    invite_catch_up_session: "Invite Catch-Up Session",
    share_support_resources: "Share Support Resources",
    schedule_call: "Schedule a Call",
    flag_for_review: "Flag for Manual Review",
    completion_push: "Completion Push",
    friendly_check_in: "Friendly Check-In"
  }.freeze

  belongs_to :course
  has_one :ai_insight
  has_many :interventions
  has_many :activity_logs

  enum :status, { active: 0, contacted: 1, recovered: 2, dropped: 3, completed: 4 }

  NEW_STUDENT_GRACE_DAYS = 14

  def risk_score
    return cached_risk_score if cached_risk_score.present? && risk_evaluated_at.present?

    current_assessment.risk_score
  end

  def risk_level
    return cached_risk_level if cached_risk_level.present? && risk_evaluated_at.present?

    current_assessment.risk_level
  end

  def risk_type
    return cached_risk_type.to_sym if cached_risk_type.present? && risk_evaluated_at.present?

    current_assessment.risk_type
  end

  def recommended_intervention
    return cached_recommended_intervention.to_sym if cached_recommended_intervention.present? && risk_evaluated_at.present?

    current_assessment.recommended_intervention
  end

  def recommended_intervention_label
    INTERVENTION_LABELS.fetch(recommended_intervention)
  end

  def risk_reasons
    return cached_risk_reasons if cached_risk_reasons.present? && risk_evaluated_at.present?

    current_assessment.risk_reasons
  end

  def behaviour_pattern
    return cached_behaviour_pattern if cached_behaviour_pattern.present? && risk_evaluated_at.present?

    current_assessment.behaviour_pattern
  end

  def follow_up_required?
    ["At Risk", "High Risk"].include?(risk_level)
  end

  def refresh_risk_snapshot!
    previous_signature = [cached_risk_level, cached_risk_type, cached_recommended_intervention]
    snapshot = build_risk_snapshot

    update!(snapshot.merge(risk_evaluated_at: Time.current))

    previous_signature != [
      snapshot[:cached_risk_level],
      snapshot[:cached_risk_type],
      snapshot[:cached_recommended_intervention]
    ]
  end

  def clear_risk_snapshot!
    update!(
      cached_risk_score: nil,
      cached_risk_level: nil,
      cached_risk_type: nil,
      cached_recommended_intervention: nil,
      cached_risk_reasons: [],
      cached_behaviour_pattern: nil,
      risk_evaluated_at: nil
    )
  end

  def priority_score
    score = risk_score

    score += 2 if course_ending_soon?

    # Avoid spam — recently contacted
    last_intervention = interventions.order(created_at: :desc).first
    if last_intervention && (Time.current - last_intervention.created_at) < 5.days
      score -= 2
    end

    # Boost if student was previously high engagement but dropped off
    score += 1 if previously_high_engagement?

    score
  end

  def engagement_change
    this_week  = activity_logs.where(created_at: 7.days.ago..).count
    last_week  = activity_logs.where(created_at: 14.days.ago...7.days.ago).count
    return nil if last_week == 0
    change = ((this_week - last_week).to_f / last_week * 100).round
    change
  end

  def expected_progress
    return 0 unless course
    ratio = course_progress_ratio
    (ratio * 100).round(1)
  end

  def overdue?
    expected_progress >= 100 && active?
  end

  def new_student?
    days_since_enrollment <= NEW_STUDENT_GRACE_DAYS
  end

  def contacted_recently?
    last_intervention = interventions.order(created_at: :desc).first
    last_intervention.present? && (Time.current - last_intervention.created_at) < 5.days
  end

  def course_ending_soon?
    days_left_in_course < 14 && days_left_in_course.positive?
  end

  def recent_logins_without_progress?
    recent_logs = activity_logs.where(created_at: 14.days.ago..)
    recent_logs.where(activity_type: :login).exists? &&
      recent_logs.where(activity_type: :lesson_completed).none?
  end

  def days_inactive
    return unless last_active_at

    ((Time.current - last_active_at) / 1.day).to_i
  end

  def days_since_enrollment
    [(Time.current.to_date - enrolled_on).to_i, 0].max
  end

  def days_left_in_course
    [course.duration_days - days_since_enrollment, 0].max
  end

  def enrolled_on
    (enrolled_at || created_at || Time.current).to_date
  end

  private

  def current_assessment
    RiskAssessment.new(self).call
  end

  def previously_high_engagement?
    enrollment_start = (enrolled_at || created_at || Time.current).beginning_of_day
    activity_logs.where(created_at: enrollment_start...(enrollment_start + 30.days)).count > 15
  end

  def build_risk_snapshot
    a = RiskAssessment.new(self).call
    {
      cached_risk_score: a.risk_score,
      cached_risk_level: a.risk_level,
      cached_risk_type: a.risk_type.to_s,
      cached_recommended_intervention: a.recommended_intervention.to_s,
      cached_risk_reasons: a.risk_reasons,
      cached_behaviour_pattern: a.behaviour_pattern
    }
  end

  def course_progress_ratio
    return 0 unless course.duration_days.to_i.positive?

    [days_since_enrollment.to_f / course.duration_days, 1.0].min
  end

  def enrollment_time
    (enrolled_at || created_at || Time.current).beginning_of_day
  end
end
