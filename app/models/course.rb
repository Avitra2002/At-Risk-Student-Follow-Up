class Course < ApplicationRecord
  has_many :lessons, -> { order(:position) }
  has_many :students
end
