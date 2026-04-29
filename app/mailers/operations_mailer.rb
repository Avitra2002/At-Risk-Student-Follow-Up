class OperationsMailer < ApplicationMailer
  def daily_risk_digest(review_items:, refreshed_at:)
    @review_items = review_items
    @refreshed_at = refreshed_at

    mail(
      to: ENV.fetch("ADMIN_NOTIFICATION_EMAIL", "ops@example.com"),
      subject: "Daily at-risk student review digest"
    )
  end
end
