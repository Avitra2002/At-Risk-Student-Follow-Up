class AiInsightService
  MODEL = "llama3.1"

  def self.call(student)
    new(student).generate
  end

  def initialize(student)
    @student = student
    @client  = Ollama.new(credentials: { address: "http://localhost:11434" })
  end

  def generate
    response = @client.generate(
      { model: MODEL, prompt: build_prompt, stream: false }
    )

    raw    = response.dig(0, "response") || ""
    parsed = parse(raw)

    {
      internal_summary:   parsed[:internal_summary],
      risk_reasoning:     parsed[:risk_reasoning],
      recommended_action: parsed[:recommended_action],
      suggested_message:  parsed[:suggested_message],
      recovery_plan:      parsed[:recovery_plan],
      generated_at:       Time.current,
      stale:              false
    }
  end

  private

  def build_prompt
    days_inactive  = ((Time.current - @student.last_active_at) / 1.day).to_i
    gap            = (@student.expected_progress - @student.progress_percentage).round
    days_remaining = @student.course.duration_days - (Time.current.to_date - Student::COURSE_START).to_i
    lessons        = @student.course.lessons.order(:position)
    total_lessons  = lessons.count
    completed_count = ((@student.progress_percentage / 100.0) * total_lessons).floor
    completed       = lessons.first(completed_count).map(&:title)
    remaining       = lessons.drop(completed_count).map(&:title)

    <<~PROMPT
      You are an internal tool helping a student success team at an online learning platform.
      A student has been flagged as at risk. Based on the data below, generate a structured response.

      Student data:
      - Name: #{@student.name}
      - Course: #{@student.course.name}
      - Progress: #{@student.progress_percentage.to_i}% (expected: #{@student.expected_progress.to_i}%)
      - Progress gap: #{gap}% behind schedule
      - Days inactive: #{days_inactive}
      - Days remaining in course: #{days_remaining}
      - Risk level: #{@student.risk_level}
      - Behaviour pattern: #{@student.behaviour_pattern}
      - Risk reasons: #{@student.risk_reasons.join(", ")}
      - Completed lessons (#{completed.count}/#{total_lessons}): #{completed.last(3).join(", ")}
      - Remaining lessons (#{remaining.count}): #{remaining.first(5).join(", ")}#{"..." if remaining.count > 5}

      Respond in exactly this format with no extra text:

      INTERNAL_SUMMARY: <2-3 sentence summary of the student's situation for the ops team>
      RISK_REASONING: <1-2 sentences explaining why this student is at risk>
      RECOMMENDED_ACTION: <one specific action the team should take>
      SUGGESTED_MESSAGE: <a short, friendly message to send directly to the student — do not mention risk scores or internal metrics>
      RECOVERY_PLAN: <a structured 2-3 week plan referencing specific upcoming lessons. Format as: Week 1: ... | Week 2: ... | Week 3: ...>
    PROMPT
  end

  def parse(raw)
    {
      internal_summary:   extract(raw, "INTERNAL_SUMMARY"),
      risk_reasoning:     extract(raw, "RISK_REASONING"),
      recommended_action: extract(raw, "RECOMMENDED_ACTION"),
      suggested_message:  extract(raw, "SUGGESTED_MESSAGE"),
      recovery_plan:      extract(raw, "RECOVERY_PLAN")
    }
  end

  def extract(text, key)
    match = text.match(/#{key}:\s*(.+?)(?=\n[A-Z_]+:|$)/m)
    match ? match[1].strip : ""
  end
end
