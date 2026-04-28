class StudentsController < ApplicationController
  before_action :set_student, only: [:show, :generate_insight, :log_intervention]

  #/students or /
  def index
    students = Student.includes(:course, :activity_logs).where.not(status: [:completed, :dropped])
    students = students.joins(:course).where(courses: { id: params[:course_id] }) if params[:course_id].present?
    @students = students.sort_by { |s| -s.priority_score }
    @students = @students.select { |s| s.risk_level == params[:risk_level] } if params[:risk_level].present?
    @courses = Course.order(:name)
  end

  # GET /students/:id
  def show
    @activity_logs = @student.activity_logs.order(created_at: :desc).limit(20)
    @interventions = @student.interventions.order(created_at: :desc)
    @ai_insight    = @student.ai_insight
    @weekly_activity = weekly_activity_data(@student)
  end

  def generate_insight
    insight = AiInsightService.call(@student)
    @student.ai_insight&.destroy #calls .destroy if it exists
    @student.create_ai_insight!(insight)
    redirect_to @student #GET /students/:id page refresh
  end

  def log_intervention
    @student.interventions.create!(
      action_type: params[:action_type],
      notes:       params[:notes],
      outcome:     :pending
    )
    @student.update!(status: :contacted)
    # Only mark stale for manual interventions, not when sending the AI message itself
    @student.ai_insight&.update!(stale: true) unless params[:action_type] == "message_sent"
    redirect_to @student
  end

  private

  def set_student
    @student = Student.find(params[:id])
  end

  def weekly_activity_data(student)
    start_date = [student.enrolled_at.to_date, Student::COURSE_START].max
    weeks = (0..15).map { |i| start_date + (i * 7) }.select { |w| w <= Date.today }
    weeks.map do |week_start|
      week_end = week_start + 7.days
      count = student.activity_logs.where(created_at: week_start.beginning_of_day...week_end.beginning_of_day).count
      { label: week_start.strftime("%b %d"), count: count }
    end
  end
end
