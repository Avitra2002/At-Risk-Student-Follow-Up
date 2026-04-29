class GenerateStudentInsightJob < ApplicationJob
  queue_as :background

  discard_on ActiveJob::DeserializationError

  def perform(student_id)
    student = Student.find(student_id)
    insight = AiInsightService.generate_analysis(student)

    if student.ai_insight.present?
      student.ai_insight.update!(insight)
    else
      student.create_ai_insight!(insight)
    end
  end
end
