# Student Follow-Up Tool Report

## 1. Problem Background

The product is designed for an internal student success team that needs to identify disengaged learners early, understand why they are struggling, and decide what intervention to take next.

A simple list of inactive students is not enough. In practice, support teams need three things at the same time:

1. prioritisation: who needs attention first
2. context: why this student is being surfaced
3. actionability: what the next best intervention should be

That framing shaped the app into an operations workflow rather than a generic CRM or analytics dashboard.

## 2. Product Scope and Features

The app is built around three connected workflows.

### Triage dashboard

- Shows only students who currently require attention
- Sorts them by priority rather than by name or raw inactivity
- Supports filtering by course, risk level, and student search
- Surfaces key signals at a glance: last activity, actual vs expected progress, risk level, and behaviour pattern
- Includes a manual button to queue a risk refresh on demand

### Student detail page

- Explains why the student was flagged using human-readable reasons
- Shows actual vs expected progress and recent activity history
- Displays the current risk type and recommended intervention
- Separates internal AI analysis from student-facing outreach
- Lets an admin generate analysis, generate a draft message, edit it, then send and log the intervention

### Intervention tracking

- Stores action type, notes, outcome, and any AI-generated message that was actually used
- Supports outcome updates such as `responded`, `improved`, and `no_change`
- Aggregates intervention effectiveness by action type on the interventions page

### Dashboard Images

#### Triage dashboard

![Triage dashboard](screenshots/Triage.png)

This view shows the main operating surface for the student success team. It demonstrates how the app prioritises students by risk and gives admins enough context to decide who needs attention first.

#### Student detail and risk explanation

![Student Detail](screenshots/student_details.png)

This screen shows why a student was flagged, including their risk level, behaviour pattern, expected versus actual progress, and recommended intervention. It highlights the explainability of the rule-based system rather than surfacing a black-box score.

#### AI analysis and outreach workflow

![AI analysis and Outreach](screenshots/ai_analysis.png)

This section shows how AI supports the admin workflow after the student has already been classified by explicit rules. It is useful for demonstrating that AI is used to speed up review and drafting, not to make the core risk decision on its own.

## 3. Technical Approach

The application is intentionally simple and server-rendered in Rails. I prioritised explainability and workflow clarity over architectural complexity.

### Main data model

- `Student`: stores student state, progress-related helpers, and cached risk snapshot fields
- `Course` and `Lesson`: provide the course timeline and lesson ordering needed for expected progress and recovery planning
- `ActivityLog`: records student engagement events such as logins and lesson completion
- `Intervention`: records support actions and their outcomes
- `AiInsight`: stores internal analysis, recommended action text, recovery plan, and suggested student message

### Main application layers

- `Student` model: student state, snapshot access, and workflow helpers
- `RiskAssessment`: rule-based risk scoring, classification, and intervention recommendation
- `StudentsController`: dashboard, student detail, AI generation, and intervention logging workflow
- `InterventionsController`: intervention history and effectiveness summary
- `AiInsightService`: AI prompt construction, parsing, and fallback behavior
- background jobs: snapshot refresh, insight generation, and digest triggering

This keeps controllers thin and isolates the rules engine in a plain Ruby object that is easier to test and change without bloating the persistence model.

### ER diagram

```mermaid
erDiagram
    COURSE ||--o{ STUDENT : has_many
    COURSE ||--o{ LESSON : has_many
    STUDENT ||--o{ ACTIVITY_LOG : has_many
    STUDENT ||--o{ INTERVENTION : has_many
    STUDENT ||--o| AI_INSIGHT : has_one

    COURSE {
      bigint id PK
      string name
      integer duration_days
    }

    STUDENT {
      bigint id PK
      bigint course_id FK
      string name
      string email
      datetime enrolled_at
      datetime last_active_at
      float progress_percentage
      integer status
      integer cached_risk_score
      string cached_risk_level
      string cached_risk_type
      string cached_recommended_intervention
      jsonb cached_risk_reasons
      string cached_behaviour_pattern
      datetime risk_evaluated_at
    }

    LESSON {
      bigint id PK
      bigint course_id FK
      string title
      integer position
    }

    ACTIVITY_LOG {
      bigint id PK
      bigint student_id FK
      integer activity_type
      jsonb metadata
      datetime created_at
    }

    INTERVENTION {
      bigint id PK
      bigint student_id FK
      integer action_type
      integer outcome
      text notes
      text ai_message_used
      datetime created_at
    }

    AI_INSIGHT {
      bigint id PK
      bigint student_id FK
      text internal_summary
      text risk_reasoning
      text recommended_action
      text recovery_plan
      text suggested_message
      boolean stale
      datetime generated_at
    }
```

### Class and component diagram

```mermaid
classDiagram
    class StudentsController {
      +dashboard()
      +index()
      +show()
      +generate_insight()
      +generate_message()
      +log_intervention()
      +refresh_risk_snapshots()
    }

    class InterventionsController {
      +index()
      +update_outcome()
    }

    class Student {
      +risk_score()
      +risk_level()
      +risk_type()
      +recommended_intervention()
      +priority_score()
      +expected_progress()
      +follow_up_required()
      +refresh_risk_snapshot!()
      +clear_risk_snapshot!()
    }

    class RiskAssessment {
      +call()
      +risk_score
      +risk_level
      +risk_type
      +recommended_intervention
      +risk_reasons
      +behaviour_pattern
    }

    class Intervention
    class ActivityLog
    class Course
    class Lesson
    class AiInsight

    class AiInsightService {
      +generate_analysis(student)
      +generate_message(student, existing_insight)
    }

    class DailyStudentRiskRefreshJob {
      +perform()
    }

    class RefreshStudentRiskSnapshotJob {
      +perform(student_id)
    }

    class GenerateStudentInsightJob {
      +perform(student_id)
    }

    class OperationsMailer {
      +daily_risk_digest(review_items, refreshed_at)
    }

    class StudentOutreachMailer {
      +follow_up_message(student, message_body)
    }

    StudentsController --> Student
    Student --> RiskAssessment
    StudentsController --> AiInsightService : generate_insight, generate_message
    StudentsController --> RefreshStudentRiskSnapshotJob
    StudentsController --> StudentOutreachMailer
    InterventionsController --> Intervention
    Student --> Course
    Student --> ActivityLog
    Student --> Intervention
    Student --> AiInsight
    Course --> Lesson
    DailyStudentRiskRefreshJob --> RefreshStudentRiskSnapshotJob
    RefreshStudentRiskSnapshotJob --> Student
    RefreshStudentRiskSnapshotJob --> GenerateStudentInsightJob
    DailyStudentRiskRefreshJob --> OperationsMailer
    GenerateStudentInsightJob --> AiInsightService : background refresh
    AiInsightService --> Lesson
```

### Sequence diagram: on-demand admin flow

```mermaid
sequenceDiagram
    actor Admin
    participant UI as Student Detail Page
    participant StudentsController
    participant Student
    participant Risk as RiskAssessment
    participant AI as AiInsightService
    participant Insight as AiInsight
    participant Mailer as StudentOutreachMailer
    participant RefreshJob as RefreshStudentRiskSnapshotJob

    Admin->>UI: Open student detail page
    UI->>StudentsController: GET /students/:id
    StudentsController->>Student: load student, logs, interventions, insight
    StudentsController-->>UI: render detail page

    Admin->>UI: Click Generate Analysis
    UI->>StudentsController: POST /students/:id/generate_insight
    StudentsController->>Student: refresh snapshot if missing
    Student->>Risk: evaluate current risk state
    StudentsController->>AI: generate_analysis(student)
    AI-->>StudentsController: summary + reasoning + action + plan
    StudentsController->>Insight: create/update ai_insight
    StudentsController-->>UI: redirect to detail page

    Admin->>UI: Click Generate Message
    UI->>StudentsController: POST /students/:id/generate_message
    StudentsController->>AI: generate_message(student, insight)
    AI-->>StudentsController: suggested message
    StudentsController->>Insight: update suggested_message
    StudentsController-->>UI: redirect to detail page

    Admin->>UI: Edit draft and click Send & Log
    UI->>StudentsController: POST /students/:id/log_intervention
    StudentsController->>Student: create intervention, mark contacted, clear snapshot
    StudentsController->>RefreshJob: enqueue refresh
    StudentsController->>Mailer: enqueue outreach email
    StudentsController-->>UI: redirect with delivery preview
```

### Sequence diagram: background refresh flow

```mermaid
sequenceDiagram
    participant Trigger as Scheduler / Manual Queue
    participant DailyJob as DailyStudentRiskRefreshJob
    participant RefreshJob as RefreshStudentRiskSnapshotJob
    participant Student
    participant Risk as RiskAssessment
    participant InsightJob as GenerateStudentInsightJob
    participant AI as AiInsightService
    participant Insight as AiInsight
    participant OpsMailer as OperationsMailer

    Trigger->>DailyJob: perform
    loop each active student
      DailyJob->>RefreshJob: perform_now(student_id)
      RefreshJob->>Student: refresh_risk_snapshot!
      Student->>Risk: evaluate score, type, reasons, intervention
      alt follow-up required and insight stale or changed
        RefreshJob->>InsightJob: enqueue generate insight
        InsightJob->>AI: generate_analysis(student)
        AI-->>InsightJob: summary + reasoning + action + optional plan
        InsightJob->>Insight: create/update ai_insight
      end
      RefreshJob-->>DailyJob: optional review item
    end
    alt high-risk review items present
      DailyJob->>OpsMailer: daily_risk_digest(review_items)
    end
```

## 4. How At-Risk Students Are Identified

I used a deterministic rule-based approach rather than a predictive model. For this assignment, explainability is more valuable than simulated machine learning accuracy.

### Risk score inputs

The score is driven by:

- days inactive (tiered: >7 days, >14 days, >30 days, >90 days)
- gap between expected progress and actual progress
- recent logins without lesson completion
- course nearing completion
- historical engagement drop-off

Expected progress is calculated from each student's own enrollment date and course duration. This avoids the unrealistic assumption that all students should be measured against one global cohort timeline.

### Logic summary

The rules engine uses a small set of related metrics, each with a different purpose:

| Metric | Purpose |
|---|---|
| `expected_progress` | Personalised pacing benchmark based on enrollment date and course duration |
| `risk_score` | Base concern level from inactivity, progress gap, and signs of being active but stuck |
| `risk_level` | Urgency bucket: `Healthy`, `Watch`, `At Risk`, or `High Risk` |
| `priority_score` | Queue ordering score for the ops team, used to sort the list by action priority |
| `risk_type` | Human-interpretable explanation of the disengagement pattern |
| `recommended_intervention` | Suggested next action mapped from the risk type |

In practice:

- `expected_progress` answers whether the student is ahead, on track, or behind their own timeline
- `risk_score` measures how concerning the student state is
- `priority_score` starts from the risk score, then adjusts for operational urgency such as course ending soon, recent contact, or earlier strong engagement followed by drop-off
- `risk_type` translates the score and activity pattern into categories such as `mid_course_disengagement`, `active_but_stuck`, or `repeated_inactivity_after_outreach`
- `recommended_intervention` is chosen from the risk type first, and AI is used only after that step to explain and draft content

### Risk level

The score is translated into four operational levels:

- `Healthy`
- `Watch`
- `At Risk`
- `High Risk`

Only `At Risk` and `High Risk` students are surfaced on the triage dashboard.

### Risk type and intervention mapping

On top of the numeric score, the app classifies the student into an interpretable risk pattern such as:

- new student monitoring
- early dropout
- mid-course disengagement
- active but stuck
- consistently low progress
- near-completion stall
- repeated inactivity after outreach
- general disengagement

Each risk type maps to a recommended intervention. Examples:

- `mid_course_disengagement` -> `check_in_plus_study_plan`
- `consistently_low_progress` -> `share_support_resources`
- `repeated_inactivity_after_outreach` -> `schedule_call`
- `general_disengagement` with score `>= 9` -> `flag_for_review`

Two important edge-case fixes were made during development:

- new students within the 14-day grace period are kept in `new_student_monitoring` instead of being prematurely classified as `early_dropout`
- repeated inactivity after outreach only escalates if the latest relevant outreach is old enough and still unresolved (`pending` or `no_change`)

## 5. Background Daily and On-Demand Processing

The app supports both scheduled-style background processing and manual refresh.

### Daily background refresh

`DailyStudentRiskRefreshJob` iterates through active students and calls `RefreshStudentRiskSnapshotJob`.

That job:

- recalculates the risk snapshot
- caches risk score, level, type, reasons, intervention, and behaviour pattern on the student
- determines whether AI insight should be refreshed
- triggers internal analysis generation if needed
- returns high-risk review items for the daily digest

At the end of the daily pass, `OperationsMailer.daily_risk_digest` is queued only if there are high-risk cases that need review.

This makes the dashboard feel fast because most decisions are already computed before an admin opens the app.

### On-demand flow

Admins can also act manually:

- queue a refresh from the dashboard
- regenerate internal analysis from the student page
- generate a student-facing message only after internal review
- log the intervention that was actually taken

This gives a useful balance: routine work is automated in the background, but sensitive communication stays human-controlled.

## 6. How AI Is Used

AI is used as a decision-support layer, not as the source of truth.

The system first decides the student's risk type and recommended intervention using explicit logic. Only after that does AI generate:

- an internal summary
- risk reasoning
- a recommended action phrased for an ops user
- a recovery plan for study-plan cases
- a student-facing outreach draft on demand

This order matters. It prevents the model from inventing its own intervention strategy and keeps the workflow auditable.

The prompt content is intervention-specific. For example:

- `check_in_plus_study_plan` cases include recovery plans tied to upcoming lessons
- `share_support_resources` cases emphasise specific support channels
- `schedule_call` cases explain why written outreach is no longer enough

The service also has a fallback path. If Ollama is unavailable, the app still produces a valid deterministic payload so the workflow remains usable during demo and evaluation.

## 7. Key Trade-Offs

### Why rule-based logic instead of predictive ML

- easier to explain and defend
- easier to test
- easier to refine quickly during product iteration

The trade-off is that the model is less adaptive than a trained risk classifier.

### Why server-rendered Rails instead of a heavier frontend

- faster to build and review
- strong fit for admin workflows
- lower complexity for this assignment scope

The trade-off is less client-side interactivity and fewer advanced visual analytics.

### Why cache risk snapshots

- improves dashboard performance
- makes daily batch processing possible
- allows consistent ops review

The trade-off is that cached snapshots must be refreshed to reflect new activity.

## 8. What I Would Improve With More Time

- make intervention outcomes drive stronger workflow transitions, not just reporting and one escalation rule
- add richer cohort analytics and trend views
- make thresholds configurable by admins instead of hard-coded
- add delivery integrations such as SendGrid, CRM logging, or Slack alerts
- improve intervention effectiveness analytics over time, not only by simple counts
- add recurring scheduling infrastructure for the daily job in deployment
- introduce policy/versioning around risk rules so tuning changes are traceable
- improve AI prompt tuning and output evaluation so internal summaries, reasoning, and outreach drafts are more consistent
- add course-specific retrieval/context injection so AI can reference the most relevant support resources and guidance more accurately
- experiment with a hybrid rules-plus-ML approach once enough historical intervention outcome data is available
- add more end-to-end tests around background jobs, stale insights, and refresh behavior

## 9. Summary

This app is designed as a practical internal operations tool rather than a generic dashboard. Its main value is that it joins prioritisation, explanation, and action into one flow:

- identify which students need attention
- explain the logic behind that decision
- support the admin with AI-generated analysis and outreach drafts
- record what happened so interventions become trackable over time

The result is a lightweight but coherent system for at-risk student follow-up, with clear rules, human oversight, and enough automation to make the workflow useful in practice.

## 10. Assumptions

- activity logs are treated as a practical proxy for engagement, even though they do not capture the full quality of learning
- expected progress assumes a roughly linear learning pace across the course timeline
- intervention outcomes are only partially used in decision logic; they currently influence reporting and selected escalation behavior rather than a full workflow state machine
- lesson completion is treated as a stronger signal of progress than login activity alone
- the admin remains the final decision-maker for outreach, even when AI analysis and draft messages are available

## 11. Known Limitations and Future Fixes

- rule-based thresholds are hand-tuned rather than statistically calibrated
  - future fix: tune weights and thresholds against historical engagement and intervention outcome data
- cached risk snapshots can appear stale until the next refresh
  - future fix: add stronger snapshot freshness cues and more event-driven refresh triggers after important updates
- duplicate student names can make manual inspection confusing
  - future fix: surface a stronger unique identifier such as email or student ID more prominently in the UI
- the current dataset is heavily skewed toward long inactivity periods
  - future fix: rebalance demo data and validate scoring against more realistic distributions
- intervention outcomes do not yet drive a full lifecycle state model
  - future fix: introduce clearer state transitions such as awaiting response, improving, recovered, and escalated
- outcome tracking is currently manual — ops team updates results via the Past Actions panel
  - future fix: add an `AutoEvaluateInterventionJob` that runs ~7 days after a `message_sent` intervention is logged, checks whether `last_active_at` or `progress_percentage` improved since the intervention date, and sets the outcome automatically (`responded`, `improved`, or `no_change`); manual updates before the 7-day window take precedence

## 12. Example Decision Walkthrough

One simplified example helps show how the rules connect.

Example student:

- enrolled 60 days ago in a 120-day course
- expected progress: about `50%`
- actual progress: `30%`
- last active: `35 days ago`

Worked logic:

- the student is inactive for more than 30 days, so inactivity adds a strong penalty
- the student is about 20 percentage points behind expected progress, so the progress gap adds another penalty
- together, those signals place the student in an `At Risk` range
- the broader behavior pattern is identified as `mid_course_disengagement`
- that pattern maps to the intervention `check_in_plus_study_plan`
- AI is then used to explain why that recommendation is reasonable and to draft the internal summary and student-facing follow-up

This example captures the intended flow of the system:

1. calculate signals
2. score urgency
3. classify the pattern
4. recommend the intervention
5. use AI to support the admin review step

## 13. Deployment and Operational Notes

- the application requires a Rails environment and PostgreSQL database
- Ollama is optional but recommended if live AI generation is required; otherwise the fallback path keeps the workflow usable
- background jobs are needed for daily risk refresh, AI insight generation, and email delivery
- email workflows currently assume an app mailer setup and can later be connected to production delivery providers such as SendGrid or Postmark
- the daily refresh flow is most useful when paired with deployment-level scheduling infrastructure so it runs automatically without manual triggering
