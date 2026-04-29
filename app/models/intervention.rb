class Intervention < ApplicationRecord
  belongs_to :student
  enum :action_type, { message_sent: 0, call_scheduled: 1, plan_shared: 2, escalated: 3, flagged_for_review: 4 }
  enum :outcome, { pending: 0, responded: 1, improved: 2, no_change: 3 }
end
