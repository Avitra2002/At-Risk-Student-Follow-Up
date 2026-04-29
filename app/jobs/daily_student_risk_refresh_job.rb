class DailyStudentRiskRefreshJob < ApplicationJob
  queue_as :background

  def perform
    review_items = []

    Student.where.not(status: [:completed, :dropped]).find_each do |student|
      result = RefreshStudentRiskSnapshotJob.perform_now(student.id)
      review_items << result if result.present?
    end

    high_risk_items = review_items.select { |r| r[:risk_level] == "High Risk" }
    return if high_risk_items.empty?

    OperationsMailer.daily_risk_digest(
      review_items: high_risk_items,
      refreshed_at: Time.current
    ).deliver_later
  end
end
