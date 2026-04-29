# At-Risk Student Follow-Up Tool

## Problem and Approach

Vertical Institute needs an internal tool to spot students falling behind, understand why, and act quickly without manual triage. This was approached as an operations workflow supporting three decisions at once: who to prioritise, why they were flagged, and what the best next action is.

The result is a Rails app with a triage dashboard, student detail page, intervention logging, and an AI-assisted review flow. Key layers: `Student` (state and snapshot access), `RiskAssessment` (rule-based risk engine), `AiInsightService` (AI generation), and background jobs for precomputed refresh.

Core records: `Student` (progress, status, cached risk snapshot), `Course` and `Lesson` (timeline and expected pace), `ActivityLog` (engagement signals), `Intervention` (actions and outcomes), and `AiInsight` (internal analysis and outreach draft).

Seed data is included so the app can be reviewed immediately without any manual setup beyond the normal Rails database setup. Student and activity data was sourced from the open-source OULAD dataset and data engineered to fit the app's data model.

## Main Product Flow

The dashboard is the entry point for the internal team. It prioritises only students who currently need attention and surfaces the most useful signals at a glance: course, last activity, actual progress, expected progress, risk level, and behaviour pattern. The student detail page then explains the decision — why the student was flagged, how far behind they are, what disengagement pattern they match, and what the recommended intervention is. This is also where the admin generates internal AI analysis, drafts a follow-up message, edits it, and logs the final action.

## How At-Risk Students Are Identified

A deterministic rule-based system was used rather than a predictive model. For this assignment, explainability is more useful than trying to simulate machine learning accuracy with a small demo dataset.

Each student is evaluated using a few simple signals:

- inactivity duration (tiered: more than 7, 14, 30, or 90 days inactive)
- gap between actual progress and expected progress
- recent logins without lesson completion
- course urgency, such as being close to the end date
- recent intervention history, to avoid repeated outreach too quickly
- earlier strong engagement followed by drop-off

Expected progress is personalised. Instead of assuming every student follows one cohort timeline, the app calculates expected progress from the student’s own `enrolled_at` date and the course duration. That makes the follow-up logic more realistic for rolling enrollments.

These signals produce a `risk_score`, which maps to a `risk_level` (`Healthy`, `Watch`, `At Risk`, or `High Risk`) and a `priority_score` that reorders the queue for operational urgency. On top of the score, the app classifies each student into an interpretable pattern such as `mid_course_disengagement`, `active_but_stuck`, or `repeated_inactivity_after_outreach`, and maps that directly to a `recommended_intervention`. A student who has gone quiet mid-course is mapped to `check_in_plus_study_plan`; one who stayed inactive after earlier outreach escalates to `schedule_call`. Only `At Risk` and `High Risk` students appear on the dashboard.

One deliberate product decision was avoiding premature escalation. New students are kept in a grace period rather than being treated as drop-off cases too early, and repeated inactivity after outreach only escalates when the previous intervention is old enough and still unresolved.

## How AI Is Used

The AI feature is designed as decision support, not as the decision-maker. The app first determines the student’s risk type and recommended intervention using explicit rules. Only after that does AI help with:

- a short internal summary of the student’s situation
- reasoning on why the student is at risk
- a recommended action phrased for the ops team
- a recovery plan for catch-up cases
- a suggested student-facing follow-up message

It keeps the workflow auditable and prevents the model from inventing its own intervention strategy. In other words, AI explains and drafts, but it does not replace the risk logic.

Human review is kept in the loop. The admin must review the internal analysis before using the suggested message, can edit it before sending, and the final action is logged in the intervention history — a better fit for a real student support workflow than automatic outreach.

The AI layer supports a deterministic fallback path if Ollama is unavailable. That means the workflow remains usable during evaluation even without a live model.

## Key Trade-Offs

A few deliberate trade-offs were made to keep the feature practical and maintainable:

- Rule-based logic over predictive ML — easier to explain, test, and tune quickly.
- Server-rendered Rails over a heavier frontend — strong fit for an internal admin workflow at this scope.
- Risk snapshot fields cached on the student so the dashboard loads fast, at the cost of needing explicit refresh behaviour.
- AI kept as a draft-generation layer with admin approval rather than automating outreach — communication quality matters more than removing one extra click.

## What I Would Improve With More Time

- make thresholds and intervention rules configurable by admins instead of hard-coded
- integrate with mailing services/ CMS
- automate intervention outcome tracking — when a `message_sent` intervention is logged, a background job would run ~7 days later to check whether `last_active_at` or `progress_percentage` improved and set the outcome automatically, with manual updates taking precedence
- expand the intervention lifecycle into a clearer state machine with richer outcome tracking
- introduce a hybrid rules-plus-ML approach once enough historical outcome data exists
