class RefreshStudentRiskSnapshotJob < ApplicationJob
  queue_as :background

  discard_on ActiveJob::DeserializationError

  def perform(student_id)
    student = Student.find(student_id)
    insight_needs_refresh = student.follow_up_required? &&
      (student.ai_insight.blank? || student.ai_insight.stale?)
    recommendation_changed = student.refresh_risk_snapshot!
    needs_admin_review = student.follow_up_required? && (insight_needs_refresh || recommendation_changed)

    if student.follow_up_required?
      if insight_needs_refresh || recommendation_changed
        GenerateStudentInsightJob.perform_later(student.id)
      end
    elsif student.ai_insight.present?
      student.ai_insight.update!(stale: true)
    end

    return unless needs_admin_review

    {
      student_id: student.id,
      name: student.name,
      course: student.course.name,
      risk_level: student.risk_level,
      risk_type: student.risk_type,
      recommended_intervention: student.recommended_intervention
    }
  end
end
