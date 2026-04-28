class Student < ApplicationRecord
  belongs_to :course
  has_one :ai_insight
  has_many :interventions
  has_many :activity_logs

  enum :status, { active: 0, contacted: 1, recovered: 2, dropped: 3, completed: 4 }

  COURSE_START = Date.new(2025, 11, 1)
  NEW_STUDENT_GRACE_DAYS = 14

  def risk_score
    return 0 if new_student?

    score = 0
    days_inactive = (Time.current - last_active_at) / 1.day
    score += 3 if days_inactive > 30
    score += 2 if days_inactive > 14
    score += 1 if days_inactive > 7

    score += progress_gap_score

    recent_logs = activity_logs.where(created_at: 14.days.ago..)
    if recent_logs.where(activity_type: :login).exists? &&
       recent_logs.where(activity_type: :lesson_completed).none?
      score += 2
    end

    score
  end

  def priority_score
    score = risk_score

    # Urgency — course ending soon
    days_left = course.duration_days - (Time.current.to_date - COURSE_START).to_i
    score += 2 if days_left < 14 && days_left > 0

    # Avoid spam — recently contacted
    last_intervention = interventions.order(created_at: :desc).first
    if last_intervention && (Time.current - last_intervention.created_at) < 5.days
      score -= 2
    end

    # Boost if student was previously high engagement but dropped off
    score += 1 if previously_high_engagement?

    score
  end

  def risk_level
    case risk_score
    when 0..2 then "Healthy"
    when 3..5 then "Watch"
    when 6..8 then "At Risk"
    else           "High Risk"
    end
  end

  def risk_reasons
    return ["New student — within grace period, monitoring only"] if new_student?
    return ["No activity recorded"] unless last_active_at

    reasons = []
    days_inactive = (Time.current - last_active_at) / 1.day
    reasons << "Inactive for #{days_inactive.to_i} days" if days_inactive > 7

    gap = expected_progress - progress_percentage
    reasons << "#{gap.round}% behind expected progress" if gap > 10

    recent_logs = activity_logs.where(created_at: 14.days.ago..)
    if recent_logs.where(activity_type: :login).exists? &&
       recent_logs.where(activity_type: :lesson_completed).none?
      reasons << "Logged in recently but completed no lessons"
    end

    reasons << "Recently contacted — avoid repeat outreach" if contacted_recently?
    reasons << "Course ending in less than 14 days" if course_ending_soon?

    reasons
  end

  def behaviour_pattern
    days_elapsed = (Time.current.to_date - COURSE_START).to_i
    course_pct   = days_elapsed.to_f / course.duration_days

    early_logs  = activity_logs.where(created_at: ...(COURSE_START + (course.duration_days * 0.33).days).to_time).count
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

  def engagement_change
    this_week  = activity_logs.where(created_at: 7.days.ago..).count
    last_week  = activity_logs.where(created_at: 14.days.ago...7.days.ago).count
    return nil if last_week == 0
    change = ((this_week - last_week).to_f / last_week * 100).round
    change
  end

  def expected_progress
    return 0 unless course
    days_elapsed = (Time.current.to_date - COURSE_START).to_i
    ratio = [[days_elapsed, 0].max.to_f / course.duration_days, 1.0].min
    (ratio * 100).round(1)
  end

  def overdue?
    expected_progress >= 100 && active?
  end

  def new_student?
    days_elapsed = (Time.current.to_date - COURSE_START).to_i
    days_elapsed <= NEW_STUDENT_GRACE_DAYS
  end

  def contacted_recently?
    last_intervention = interventions.order(created_at: :desc).first
    last_intervention.present? && (Time.current - last_intervention.created_at) < 5.days
  end

  def course_ending_soon?
    days_left = course.duration_days - (Time.current.to_date - COURSE_START).to_i
    days_left < 14 && days_left > 0
  end

  private

  def progress_gap_score
    gap = expected_progress - progress_percentage
    return 3 if gap > 30
    return 2 if gap > 15
    return 1 if gap > 5
    0
  end

  def previously_high_engagement?
    early_logs = activity_logs.where(created_at: ...(COURSE_START + 30.days).to_time).count
    early_logs > 15
  end
end
