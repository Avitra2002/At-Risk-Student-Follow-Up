# At-Risk Student Follow-Up Tool

## Problem and Approach

Vertical Institute needs a simple internal way to spot students who may be falling behind, understand why they need attention, and follow up quickly without relying on manual review alone. I approached this as an operations workflow rather than a generic analytics dashboard. The goal was not just to identify inactive students, but to support three admin decisions in one place:

- who should be prioritised first
- why the student is being flagged
- what the most appropriate next action is

The result is a Ruby on Rails app with a triage dashboard, student detail page, intervention logging, seed data, and an AI-assisted review flow. The app is intentionally server-rendered and straightforward to review. Student state and snapshot access live in the `Student` model, rule-based risk evaluation is encapsulated in `RiskAssessment`, AI generation is isolated in `AiInsightService`, and background refresh work is handled by jobs so the main dashboard stays fast.

The main records are:

- `Student`, which stores progress, current status, and cached risk snapshots
- `Course` and `Lesson`, which define the student timeline and expected pace
- `ActivityLog`, which records engagement signals such as logins and lesson completion
- `Intervention`, which records support actions and their outcomes
- `AiInsight`, which stores internal AI analysis and the suggested outreach draft

Seed data is included so the app can be reviewed immediately without any manual setup beyond the normal Rails database setup.

## Main Product Flow

The dashboard is the entry point for the internal team. It prioritises only students who currently need attention and surfaces the most useful signals at a glance: course, last activity, actual progress, expected progress, risk level, and behaviour pattern.

![Triage dashboard](screenshots/Triage.png)

The student detail page then explains the decision. It shows why the student was flagged, how far behind they are, what disengagement pattern they match, and what the recommended intervention is. This is also where the admin can generate internal AI analysis, draft a follow-up message, edit it, and log the final action.

![Student detail and AI workflow](screenshots/student_details.png)

## How At-Risk Students Are Identified

I used a deterministic rule-based system rather than a predictive model. For this assignment, explainability is more useful than trying to simulate machine learning accuracy with a small demo dataset.

Each student is evaluated using a few simple signals:

- inactivity duration (tiered: more than 7, 14, 30, or 90 days inactive)
- gap between actual progress and expected progress
- recent logins without lesson completion
- course urgency, such as being close to the end date
- recent intervention history, to avoid repeated outreach too quickly
- earlier strong engagement followed by drop-off

Expected progress is personalised. Instead of assuming every student follows one cohort timeline, the app calculates expected progress from the student’s own `enrolled_at` date and the course duration. That makes the follow-up logic more realistic for rolling enrollments.

These signals feed into several layers of logic:

- `risk_score` gives a base concern level
- `risk_level` converts that into `Healthy`, `Watch`, `At Risk`, or `High Risk`
- `priority_score` reorders the queue for operational urgency
- `risk_type` translates the pattern into a human-readable explanation
- `recommended_intervention` maps the pattern to a next step

Only `At Risk` and `High Risk` students appear on the triage dashboard. On top of the numeric score, the app classifies interpretable patterns such as:

- `mid_course_disengagement`
- `active_but_stuck`
- `consistently_low_progress`
- `near_completion_stall`
- `repeated_inactivity_after_outreach`

Those patterns are directly tied to actions. For example, a student who has gone quiet in the middle of the course is mapped to `check_in_plus_study_plan`, while a student who stayed inactive after earlier outreach escalates to `schedule_call`.

One product decision I was careful about was avoiding premature escalation. New students are kept in a grace period rather than being treated as drop-off cases too early, and repeated inactivity after outreach only escalates when the previous intervention is old enough and still unresolved.

## How AI Is Used

The AI feature is designed as decision support, not as the decision-maker.

The app first determines the student’s risk type and recommended intervention using explicit rules. Only after that does AI help with:

- a short internal summary of the student’s situation
- reasoning on why the student is at risk
- a recommended action phrased for the ops team
- a recovery plan for catch-up cases
- a suggested student-facing follow-up message

This ordering is intentional. It keeps the workflow auditable and prevents the model from inventing its own intervention strategy. In other words, AI explains and drafts, but it does not replace the risk logic.

I also kept human review in the loop. The admin must review the internal analysis before using the suggested message, can edit the message before sending, and the final action is logged in the intervention history. That is a better fit for a real student support workflow than automatic outreach.

To keep the app reviewable, the AI layer supports a deterministic fallback path if Ollama is unavailable. That means the workflow remains usable during evaluation even without a live model.

## Key Trade-Offs

I made a few deliberate trade-offs to keep the feature practical and maintainable:

- I used rule-based logic instead of predictive ML because it is easier to explain, test, and tune quickly.
- I used server-rendered Rails instead of a heavier frontend because this is an internal admin workflow, and the assignment values clarity and fundamentals over UI complexity.
- I cache risk snapshot fields on the student so the dashboard can load quickly and background refresh can precompute decisions, at the cost of needing explicit refresh behavior.
- I kept AI as a draft-generation layer with admin approval rather than automating outreach, because communication quality matters more than removing one extra click.

## Rails Execution and Maintainability

I believe the Rails execution is solid for the scope of the assignment.

The app follows conventional Rails structure with clear models, controllers, routes, views, jobs, mailers, and service objects. Controllers are relatively thin, student persistence concerns stay in the `Student` model, the risk engine is isolated in `RiskAssessment`, and AI prompt handling sits in `AiInsightService`. There is test coverage across models, controllers, jobs, mailers, and the AI service. If the product grew further, I would likely keep pushing more workflow and snapshot-refresh behavior into dedicated domain objects.

## What I Would Improve With More Time

- make thresholds and intervention rules configurable by admins instead of hard-coded
- add richer cohort analytics and intervention effectiveness trends
- expand the intervention lifecycle into a clearer state machine
- add production delivery integrations such as SendGrid or CRM logging
- improve AI prompt evaluation and consistency testing
- introduce a hybrid rules-plus-ML approach only after enough historical outcome data exists

## Summary

This project is designed to solve a practical operational problem: turning disengagement signals into a clear review and action flow for internal teams. The app prioritises students, explains why they were flagged, uses AI in a bounded and useful way, and records what happened after follow-up. For this assignment, I focused on building a clean Rails workflow with explainable logic and thoughtful AI assistance rather than adding unnecessary complexity.
