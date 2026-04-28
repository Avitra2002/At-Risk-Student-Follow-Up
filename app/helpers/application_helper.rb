module ApplicationHelper
  def risk_badge_class(risk_level)
    case risk_level
    when "High Risk" then "bg-red-100 text-red-700"
    when "At Risk"   then "bg-orange-100 text-orange-700"
    when "Watch"     then "bg-yellow-100 text-yellow-700"
    else                  "bg-green-100 text-green-700"
    end
  end

  def progress_bar_color(percentage)
    if percentage >= 70
      "bg-green-500"
    elsif percentage >= 40
      "bg-yellow-500"
    else
      "bg-red-500"
    end
  end
end
