class AiInsightService
  MODEL = ENV.fetch("OLLAMA_MODEL", "mistral-nemo")
  OLLAMA_URL = ENV.fetch("OLLAMA_URL", "http://localhost:11434")

  def self.call(student)
    generate_analysis(student)
  end

  def self.generate_analysis(student)
    new(student).generate_analysis
  end

  def self.generate_message(student, existing_insight: nil)
    new(student, existing_insight: existing_insight).generate_message
  end

  def initialize(student, existing_insight: nil)
    @student = student
    @existing_insight = existing_insight
    @client  = Ollama.new(credentials: { address: OLLAMA_URL })
  end

  def generate_analysis
    parsed = parse_analysis(generate_raw_response(analysis_prompt))
    build_analysis_payload(parsed)
  rescue StandardError
    fallback_analysis_payload
  end

  def generate_message
    extract(generate_raw_response(message_prompt), "SUGGESTED_MESSAGE").presence || fallback_suggested_message
  rescue StandardError
    fallback_suggested_message
  end

  private

  def analysis_prompt
    <<~PROMPT
      You are an internal tool helping a student success team at an online learning platform.
      The system has already classified the student's risk and recommended an intervention.
      Your job is to help an internal admin review that recommendation before any outreach is written.

      Student data:
      #{student_context_block}
      - Intervention-specific guidance: #{intervention_analysis_guidance}

      Respond in exactly this format with no extra text:

      INTERNAL_SUMMARY: <2-3 sentence summary of the student's situation for the ops team>
      RISK_REASONING: <1-2 sentences explaining why this student is at risk and whether the recommended intervention is appropriate, too strong, or too weak for this student, with a short justification>
      RECOMMENDED_ACTION: <one specific action the team should take, aligned to the recommended intervention type>
      #{study_plan_intervention? ? "RECOVERY_PLAN: <a structured 2-3 week plan referencing specific upcoming lessons. Format as: Week 1: ... | Week 2: ... | Week 3: ...>" : ""}
    PROMPT
  end

  def message_prompt
    <<~PROMPT
      You are drafting a student-facing follow-up message for an internal student success team.
      The admin has already reviewed the internal analysis and wants a message aligned to the approved intervention.

      Student data:
      #{student_context_block}
      - Internal summary: #{@existing_insight&.internal_summary}
      - Internal reasoning: #{@existing_insight&.risk_reasoning}
      - Approved action: #{@existing_insight&.recommended_action || fallback_recommended_action}
      - Messaging guidance: #{intervention_message_guidance}

      Write one short, supportive message to the student.
      Do not mention internal risk labels, scores, or that the student was flagged.
      Keep the tone warm, practical, and action-oriented.

      Respond in exactly this format with no extra text:

      SUGGESTED_MESSAGE: <message>
    PROMPT
  end

  def generate_raw_response(prompt)
    response = @client.generate(
      { model: MODEL, prompt: prompt, stream: false }
    )

    response.dig(0, "response").to_s
  end

  def parse_analysis(raw)
    {
      internal_summary:   extract(raw, "INTERNAL_SUMMARY"),
      risk_reasoning:     extract(raw, "RISK_REASONING"),
      recommended_action: extract(raw, "RECOMMENDED_ACTION"),
      recovery_plan:      extract(raw, "RECOVERY_PLAN")
    }
  end

  def extract(text, key)
    match = text.match(/#{key}:\s*(.+?)(?=\n[A-Z_]+:|\z)/m)
    match ? normalize_extracted_text(match[1]) : ""
  end

  def normalize_extracted_text(text)
    text
      .to_s
      .strip
      .gsub(/\A\*\*\s*/, "")
      .gsub(/\s*\*\*\z/, "")
      .lines
      .map { |line| line.sub(/\A\*\*\s*/, "").sub(/\s*\*\*\s*\z/, "").rstrip }
      .join("\n")
      .strip
  end

  def build_analysis_payload(parsed)
    fallback = fallback_analysis_payload

    {
      internal_summary:   parsed[:internal_summary].presence || fallback[:internal_summary],
      risk_reasoning:     parsed[:risk_reasoning].presence || fallback[:risk_reasoning],
      recommended_action: parsed[:recommended_action].presence || fallback[:recommended_action],
      suggested_message:  nil,
      recovery_plan:      study_plan_intervention? ? (parsed[:recovery_plan].presence || fallback[:recovery_plan]) : nil,
      generated_at:       Time.current,
      stale:              false
    }
  end

  def fallback_analysis_payload
    lessons = @student.course.lessons.order(:position)
    next_lessons = remaining_lessons(lessons).first(3)

    {
      internal_summary: fallback_internal_summary,
      risk_reasoning: fallback_risk_reasoning,
      recommended_action: fallback_recommended_action,
      suggested_message: nil,
      recovery_plan: study_plan_intervention? ? fallback_recovery_plan(next_lessons) : nil,
      generated_at: Time.current,
      stale: false
    }
  end

  def remaining_lessons(lessons)
    completed_count = ((@student.progress_percentage / 100.0) * lessons.count).floor
    lessons.drop(completed_count).map(&:title)
  end

  def fallback_internal_summary
    parts = []
    parts << "#{@student.name} is enrolled in #{@student.course.name} and is currently #{@student.progress_percentage.to_i}% through the course."
    parts << if @student.days_inactive
      "They have been inactive for #{@student.days_inactive} days and are tracking #{@student.expected_progress.to_i}% expected progress."
    else
      "They do not yet have any recorded activity and are tracking #{@student.expected_progress.to_i}% expected progress."
    end
    parts << "Their current risk pattern is #{format_key(@student.risk_type)}, so the recommended next step is #{@student.recommended_intervention_label.downcase}."
    parts.join(" ")
  end

  def fallback_risk_reasoning
    reasons = @student.risk_reasons.to_sentence.presence || "The student is behind their expected learning pace and needs manual follow-up."
    if @student.risk_level == "Watch" &&
       [:check_in_plus_study_plan, :schedule_call, :flag_for_review].include?(@student.recommended_intervention)
      "#{reasons}. The current recommendation may be slightly proactive for a #{format_key(@student.risk_level)} case, so the admin should confirm the student needs more than a light check-in."
    else
      "#{reasons}. #{@student.recommended_intervention_label} is reasonable here because it matches the student's #{format_key(@student.risk_type)} pattern. The admin should still review it before outreach is sent."
    end
  end

  def fallback_recommended_action
    case @student.recommended_intervention
    when :monitor_only
      "Do not send outreach yet. Monitor this student during the grace period and reassess once there is more engagement data."
    when :onboarding_support
      "Offer onboarding support and help the student restart with the first few lessons."
    when :check_in_plus_study_plan
      "Send a check-in today and share a short 2-week catch-up study plan."
    when :invite_catch_up_session
      "Invite the student to a catch-up session to unblock progress and reconnect them with the course."
    when :share_support_resources
      "Share support resources and recommend a lighter path back into the course content."
    when :schedule_call
      "Schedule a direct call with the student to understand blockers and agree on a path forward."
    when :flag_for_review
      "Flag this case for manual review by a senior team member — standard nudges have not been effective."
    when :completion_push
      "Send an urgency-based completion push focused on finishing the remaining milestones."
    else
      "Send a personalised check-in and confirm whether the student needs help getting back on track."
    end
  end

  def fallback_suggested_message
    first_name = @student.name.split.first

    case @student.recommended_intervention
    when :monitor_only
      "Hi #{first_name}, welcome to #{@student.course.name}. As you get started, let us know if you'd like any help navigating the first lessons or building an initial study routine."
    when :onboarding_support
      "Hi #{first_name}, just checking in on your start in #{@student.course.name}. If it would help, I can share a simple plan to get you moving through the first lessons this week."
    when :check_in_plus_study_plan
      "Hi #{first_name}, I wanted to check in on your progress in #{@student.course.name}. If helpful, I can send a short catch-up plan for the next couple of lessons so getting back on track feels manageable."
    when :invite_catch_up_session
      "Hi #{first_name}, I noticed you’ve been signing in but may have hit a blocker in #{@student.course.name}. If helpful, we can invite you to a catch-up session to work through the next steps together."
    when :share_support_resources
      "Hi #{first_name}, just checking in on #{@student.course.name}. If you’d like, I can share a few support resources and a lighter plan to help you rebuild momentum."
    when :schedule_call
      "Hi #{first_name}, I wanted to reach out and see if a quick call would help. Sometimes it's easier to talk through where you're at in #{@student.course.name} and figure out the best next step together."
    when :flag_for_review
      "Hi #{first_name}, I wanted to check in on your progress in #{@student.course.name}. We'd love to help you get back on track — let us know if there's anything we can do to support you."
    when :completion_push
      "Hi #{first_name}, you’re quite close to finishing #{@student.course.name}. If helpful, I can share a focused plan for the final lessons so you can complete the course with less friction."
    else
      "Hi #{first_name}, just checking in on your progress in #{@student.course.name}. Let me know if it would help to share a short plan for the next steps."
    end
  end

  def fallback_recovery_plan(next_lessons)
    lesson_list = next_lessons.presence || ["the next lesson", "the following lesson", "the next milestone"]
    [
      "Week 1: Re-engage with #{lesson_list[0]} and complete one focused study session.",
      "Week 2: Finish #{lesson_list[1] || lesson_list[0]} and confirm any blockers with the student success team.",
      "Week 3: Complete #{lesson_list[2] || lesson_list[1] || lesson_list[0]} and review progress against the catch-up plan."
    ].join(" | ")
  end

  def student_context_block
    days_inactive  = @student.days_inactive || "No recorded activity"
    gap            = (@student.expected_progress - @student.progress_percentage).round
    days_remaining = @student.days_left_in_course
    lessons        = @student.course.lessons.order(:position)
    total_lessons  = lessons.count
    completed_count = ((@student.progress_percentage / 100.0) * total_lessons).floor
    completed       = lessons.first(completed_count).map(&:title)
    remaining       = lessons.drop(completed_count).map(&:title)

    <<~DATA
      - Name: #{@student.name}
      - Course: #{@student.course.name}
      - Progress: #{@student.progress_percentage.to_i}% (expected: #{@student.expected_progress.to_i}%)
      - Progress gap: #{gap}% behind schedule
      - Days inactive: #{days_inactive}
      - Days remaining in course: #{days_remaining}
      - Risk level: #{@student.risk_level}
      - Risk type: #{format_key(@student.risk_type)}
      - Behaviour pattern: #{@student.behaviour_pattern}
      - Risk reasons: #{@student.risk_reasons.join(", ")}
      - Recommended intervention type: #{@student.recommended_intervention_label}
      - Completed lessons (#{completed.count}/#{total_lessons}): #{completed.last(3).join(", ")}
      - Remaining lessons (#{remaining.count}): #{remaining.first(5).join(", ")}#{"..." if remaining.count > 5}
    DATA
  end

  def study_plan_intervention?
    @student.recommended_intervention == :check_in_plus_study_plan
  end

  def intervention_analysis_guidance
    case @student.recommended_intervention
    when :monitor_only
      "Treat this as a grace-period case. Do not frame it as a disengagement problem yet; explain that the student is still new and should be monitored before stronger intervention is considered."
    when :onboarding_support
      "Focus on restarting momentum through the first lessons. Recommend a low-friction re-entry plan and reference the earliest remaining lessons rather than broad catch-up goals."
    when :check_in_plus_study_plan
      gap = (@student.expected_progress - @student.progress_percentage).round
      pace = gap > 30 ? "2 lessons per week" : "1-2 lessons per week"
      "Use the ordered lessons table directly. Build the reasoning and recovery plan around the next 3 remaining lessons. Given the student is #{gap}% behind, set a pace of #{pace} to realistically close the gap."
    when :invite_catch_up_session
      "Assume the student may be blocked despite some recent sign-ins. Frame the action around a synchronous catch-up session tied to the next lesson or module where momentum appears to have stalled."
    when :share_support_resources
      # TODO: replace placeholder resources with RAG-retrieved content based on student's course and progress
      <<~GUIDANCE
        Focus on reducing difficulty and rebuilding confidence. Reference the following available support resources and suggest the most relevant ones based on the student's course and situation:
        - Lesson Replays: students can re-watch any lesson recording at their own pace via the student portal
        - Help Centre: searchable FAQs and step-by-step guides at help.verticalinstitute.com
        - Weekly Live Q&A: open drop-in sessions every Thursday at 6pm for any course questions
        - Peer Study Groups: course-specific Slack channels where students can ask questions and share notes
        - 1-on-1 Tutor Sessions: bookable 30-min sessions with a course tutor via the student portal
        Recommend 2-3 of these specifically, not all of them. Keep the tone light and supportive.
      GUIDANCE
    when :schedule_call
      "Treat this as a case where written outreach has not worked. Explain why a direct call is the appropriate next step and what the team should prepare to discuss."
    when :flag_for_review
      "Explain why this case requires senior attention. Summarise what has already been tried and why standard interventions are unlikely to be effective without manual review."
    when :completion_push
      "Use the final remaining lessons or milestones to create urgency. Emphasize closeness to completion and outline the shortest realistic path to finishing."
    else
      "Keep the recommendation practical and lightweight, grounded in the current risk reasons and the next immediate learning step."
    end
  end

  def intervention_message_guidance
    case @student.recommended_intervention
    when :monitor_only
      "Keep the tone welcoming and optional. This is not a recovery message; it should feel like light onboarding support rather than outreach for a flagged student."
    when :onboarding_support
      "Keep the tone gentle and welcoming. Encourage the student to restart with the first remaining lesson and avoid urgency."
    when :check_in_plus_study_plan
      "Offer a short structured catch-up plan and mention the next couple of lessons or modules in a simple, manageable way."
    when :invite_catch_up_session
      "Invite the student to a catch-up session or support conversation. The message should suggest help with a blocker rather than independent study alone."
    when :share_support_resources
      "Mention 1-2 specific support resources (e.g. lesson replays, weekly Q&A, or tutor sessions) that would help this student. Keep the tone light and avoid making the message feel high-pressure."
    when :schedule_call
      "Keep the tone warm and low-pressure. Make it easy for the student to say yes to a call without feeling singled out."
    when :flag_for_review
      "Keep the message neutral and supportive. Do not alarm the student — the flag is an internal action, not communicated to them."
    when :completion_push
      "Emphasize that the student is close to finishing. Encourage a focused push through the final lessons or milestone."
    else
      "Keep the message practical, warm, and focused on one clear next step."
    end
  end

  def format_key(value)
    value.to_s.humanize
  end
end
