class InterventionsController < ApplicationController
  def index
    @interventions = Intervention.includes(student: :course).order(created_at: :desc)
    @effectiveness_by_action_type = build_effectiveness_rows(@interventions)
  end

  def update_outcome
    intervention = Intervention.find(params[:id])
    intervention.update!(outcome: params[:outcome])
    redirect_to student_path(intervention.student)
  end

  private

  def build_effectiveness_rows(interventions)
    grouped = interventions.group_by(&:action_type)

    Intervention.action_types.keys.map do |action_type|
      rows = grouped[action_type] || []
      total = rows.size
      responded = rows.count(&:responded?)
      improved = rows.count(&:improved?)
      pending = rows.count(&:pending?)
      no_change = rows.count(&:no_change?)

      {
        action_type: action_type,
        total: total,
        responded: responded,
        improved: improved,
        pending: pending,
        no_change: no_change,
        response_rate: percentage(responded, total),
        improvement_rate: percentage(improved, total)
      }
    end
  end

  def percentage(value, total)
    return 0 if total.zero?

    ((value.to_f / total) * 100).round
  end
end
