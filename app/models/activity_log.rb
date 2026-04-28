class ActivityLog < ApplicationRecord
  belongs_to :student
  enum :activity_type, { login: 0, lesson_completed: 1, assignment_submitted: 2, quiz_attempted: 3, enrolled: 4 }
end
