class StudentsController < ApplicationController
  before_action :set_student, only: [:show, :generate_insight, :generate_message, :log_intervention]

  #/students or /
  def dashboard
    students = apply_filters(base_student_scope)
    @students = students.sort_by { |s| -s.priority_score }
                        .select { |s| ["High Risk", "At Risk"].include?(s.risk_level) }
    @courses  = Course.order(:name)
    @dashboard = true
    render :index
  end

  def index
    students = apply_filters(base_student_scope)
    @students = students.sort_by { |s| -s.priority_score }
    @students = @students.select { |s| s.risk_level == params[:risk_level] } if params[:risk_level].present?
    @courses = Course.order(:name)
  end

  def refresh_risk_snapshots
    DailyStudentRiskRefreshJob.perform_later
    redirect_to root_path, notice: "Risk refresh queued."
  end

  # GET /students/:id
  def show
    @activity_logs = @student.activity_logs.order(created_at: :desc).limit(20)
    @interventions = @student.interventions.order(created_at: :desc)
    @ai_insight    = @student.ai_insight
    @weekly_activity = weekly_activity_data(@student)
  end

  def generate_insight
    @student.refresh_risk_snapshot! if @student.risk_evaluated_at.blank?
    insight = AiInsightService.generate_analysis(@student)

    if @student.ai_insight.present?
      @student.ai_insight.update!(insight)
    else
      @student.create_ai_insight!(insight)
    end

    redirect_to @student, notice: "Internal analysis generated."
  end

  def generate_message
    @student.refresh_risk_snapshot! if @student.risk_evaluated_at.blank?

    if @student.ai_insight.blank? || @student.ai_insight.stale?
      analysis = AiInsightService.generate_analysis(@student)
      if @student.ai_insight.present?
        @student.ai_insight.update!(analysis)
      else
        @student.create_ai_insight!(analysis)
      end
    end

    message = AiInsightService.generate_message(@student, existing_insight: @student.ai_insight)
    @student.ai_insight.update!(suggested_message: message, stale: false)

    redirect_to @student, notice: "Student message generated."
  end

  def log_intervention
    action_type = params[:action_type]
    approved_message = action_type == "message_sent" ? params[:notes] : nil
    @student.interventions.create!(
      action_type: action_type,
      ai_message_used: approved_message,
      notes:       intervention_notes(action_type),
      outcome:     :pending
    )
    @student.update!(status: :contacted)
    @student.clear_risk_snapshot!
    # Only mark stale for manual interventions, not when sending the AI message itself
    @student.ai_insight&.update!(stale: true) unless action_type == "message_sent"
    RefreshStudentRiskSnapshotJob.perform_later(@student.id)

    if approved_message.present?
      StudentOutreachMailer.follow_up_message(student: @student, message_body: approved_message).deliver_later
      flash[:delivery_title] = "Simulated Student Delivery"
      flash[:delivery_recipient] = @student.email
      flash[:delivery_subject] = "Support for your progress in #{@student.course.name}"
      flash[:delivery_body] = approved_message
    end

    redirect_to @student, notice: approved_message.present? ? "Intervention logged. Delivery preview shown below." : "Intervention logged."
  end

  private

  def base_student_scope
    Student.includes(:course, :activity_logs, :interventions, :ai_insight).where.not(status: [:completed, :dropped])
  end

  def apply_filters(students)
    students = students.joins(:course).where(courses: { id: params[:course_id] }) if params[:course_id].present?
    students = students.where("students.name ILIKE ?", "%#{params[:search]}%") if params[:search].present?
    students
  end

  def set_student
    @student = Student.find(params[:id])
  end

  def weekly_activity_data(student)
    start_date = student.enrolled_on
    weeks = (0..15).map { |i| start_date + (i * 7) }.select { |w| w <= Date.today }
    weeks.map do |week_start|
      week_end = week_start + 7.days
      count = student.activity_logs.where(created_at: week_start.beginning_of_day...week_end.beginning_of_day).count
      { label: week_start.strftime("%b %d"), count: count }
    end
  end

  def intervention_notes(action_type)
    return params[:internal_note].presence || "Sent follow-up message to student." if action_type == "message_sent"

    params[:notes]
  end
end
