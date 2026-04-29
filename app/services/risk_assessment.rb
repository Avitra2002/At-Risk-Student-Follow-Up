class RiskAssessment
  attr_reader :risk_score, :risk_level, :risk_type, :recommended_intervention,
              :risk_reasons, :behaviour_pattern

  def initialize(student)
    @student = student
  end

  def call
    @behaviour_pattern        = calculate_behaviour_pattern
    @risk_score               = calculate_risk_score
    @risk_level               = calculate_risk_level
    @risk_type                = calculate_risk_type
    @recommended_intervention = calculate_recommended_intervention
    @risk_reasons             = calculate_risk_reasons
    self
  end

  private

  attr_reader :student

  delegate :days_inactive,
           :days_since_enrollment,
           :days_left_in_course,
           :expected_progress,
           :progress_percentage,
           :course,
           :activity_logs,
           :interventions,
           :enrolled_at,
           :created_at,
           :last_active_at,
           :new_student?,
           :course_ending_soon?,
           :contacted_recently?,
           :recent_logins_without_progress?,
           to: :student

  def calculate_risk_score
    return 0 if new_student?

    score = 0
    if days_inactive
      if days_inactive > 90
        score += 6
      elsif days_inactive > 30
        score += 4
      elsif days_inactive > 14
        score += 2
      elsif days_inactive > 7
        score += 1
      end
    else
      score += 6
    end

    score += progress_gap_score
    score += 2 if recent_logins_without_progress?
    score
  end

  def calculate_risk_level
    case risk_score
    when 0..2 then "Healthy"
    when 3..5 then "Watch"
    when 6..8 then "At Risk"
    else           "High Risk"
    end
  end

  def calculate_risk_type
    return :new_student_monitoring          if new_student?
    return :repeated_inactivity_after_outreach if repeated_inactivity_after_outreach?
    return :near_completion_stall           if behaviour_pattern == "Last-Mile Dropout"
    return :early_dropout                   if behaviour_pattern == "Early Dropout"
    return :mid_course_disengagement        if behaviour_pattern == "Mid-Course Disengagement"
    return :active_but_stuck                if recent_logins_without_progress?
    return :consistently_low_progress       if behaviour_pattern == "Consistently Low Progress"

    :general_disengagement
  end

  def calculate_recommended_intervention
    case risk_type
    when :new_student_monitoring              then :monitor_only
    when :early_dropout                       then :onboarding_support
    when :mid_course_disengagement            then :check_in_plus_study_plan
    when :active_but_stuck                    then :invite_catch_up_session
    when :consistently_low_progress          then :share_support_resources
    when :repeated_inactivity_after_outreach  then :schedule_call
    when :near_completion_stall               then :completion_push
    when :general_disengagement
      risk_score >= 9 ? :flag_for_review : :friendly_check_in
    else
      :friendly_check_in
    end
  end

  def calculate_risk_reasons
    return ["New student — within grace period, monitoring only"] if new_student?

    reasons = []
    if days_inactive
      reasons << "Inactive for #{days_inactive} days" if days_inactive > 7
    else
      reasons << "No activity recorded since enrollment"
    end

    gap = expected_progress - progress_percentage
    reasons << "#{gap.round}% behind expected progress" if gap > 10
    reasons << "Logged in recently but completed no lessons" if recent_logins_without_progress?
    reasons << "Recently contacted — avoid repeat outreach"  if contacted_recently?
    reasons << "Course ending in less than 14 days"          if course_ending_soon?
    reasons
  end

  def calculate_behaviour_pattern
    return "New Student Monitoring" if new_student?

    course_pct  = course_progress_ratio
    early_logs  = activity_logs.where(created_at: enrollment_time...(enrollment_time + (course.duration_days * 0.33).days)).count
    recent_logs = activity_logs.where(created_at: 30.days.ago..).count

    if course_pct < 0.2 && progress_percentage < 5
      "Early Dropout"
    elsif early_logs > 10 && recent_logs < 3
      "Mid-Course Disengagement"
    elsif progress_percentage >= 70 && recent_logs < 3
      "Last-Mile Dropout"
    elsif progress_percentage < expected_progress * 0.5
      "Consistently Low Progress"
    else
      "Slow but Steady"
    end
  end

  def progress_gap_score
    gap = expected_progress - progress_percentage
    return 3 if gap > 30
    return 2 if gap > 15
    return 1 if gap > 5
    0
  end

  def repeated_inactivity_after_outreach?
    last_outreach = interventions
      .where(action_type: [:message_sent, :plan_shared])
      .order(created_at: :desc)
      .first

    return false unless last_outreach
    return false if last_outreach.responded? || last_outreach.improved?
    return false unless last_outreach.pending? || last_outreach.no_change?
    return false if last_outreach.created_at > 7.days.ago
    return false unless days_inactive.to_i > 14
    return false unless progress_percentage < expected_progress
    return false if last_active_at.present? && last_active_at > last_outreach.created_at

    true
  end

  def course_progress_ratio
    return 0 unless course.duration_days.to_i.positive?

    [days_since_enrollment.to_f / course.duration_days, 1.0].min
  end

  def enrollment_time
    (enrolled_at || created_at || Time.current).beginning_of_day
  end
end
