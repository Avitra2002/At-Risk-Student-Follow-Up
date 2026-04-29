class StudentOutreachMailer < ApplicationMailer
  def follow_up_message(student:, message_body:)
    @student = student
    @message_body = message_body

    mail(
      to: student.email,
      subject: "Support for your progress in #{student.course.name}"
    )
  end
end
