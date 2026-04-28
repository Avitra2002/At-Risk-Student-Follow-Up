class InterventionsController < ApplicationController
  def update_outcome
    intervention = Intervention.find(params[:id])
    intervention.update!(outcome: params[:outcome])
    redirect_to student_path(intervention.student)
  end
end
