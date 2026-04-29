# At-Risk Student Follow-Up Tool

Ruby on Rails app for identifying students who may need follow-up, explaining why they were flagged, and helping internal teams take action faster.

## What It Does

- Prioritises at-risk students in a triage dashboard
- Shows why each student was flagged using inactivity, progress gap, and engagement signals
- Generates an AI-assisted internal summary, recommended action, follow-up message, and recovery plan
- Logs interventions and tracks outcomes over time

## Stack

- Ruby `3.3.1`
- Rails `8.1.3`
- PostgreSQL
- Tailwind CSS
- Optional local AI via Ollama

## Setup

1. Install dependencies:

```bash
bundle install
```

2. Create and seed the database:

```bash
bin/rails db:setup
```

3. Start the app:

```bash
bin/dev
```

4. Open `http://localhost:3000`

`bin/dev` now starts:

- the Rails web server
- Tailwind watcher
- the Solid Queue worker / recurring job process

## Seed Data

The repo includes in-repo CSV seed data under `db/seed_data/`, so reviewers do not need any external files.

Seed data includes:

- Courses and lesson plans
- Students across different progress and engagement states
- Activity logs
- Example intervention history

To reseed:

```bash
bin/rails db:reset
```

## AI Feature

The app includes one AI-powered workflow on the student detail page.

Background/internal analysis:

- Internal summary
- Risk reasoning
- Recommended next action
- 2-3 week recovery plan

On-demand after admin review:

- Suggested follow-up message

### Ollama Mode

If you have Ollama running locally, the app will try to use it.

Expected defaults:

- URL: `http://localhost:11434`
- Model: `mistral-nemo`

Optional environment variables:

```bash
export OLLAMA_URL=http://localhost:11434
export OLLAMA_MODEL=mistral-nemo
```

### Fallback Mode

If Ollama is unavailable, the app falls back to a deterministic mock AI response built from the student data. This keeps the feature demoable during review without requiring external setup.

## Main Screens

- `/` - Triage dashboard for highest-priority students
- `/students` - Full student directory with search and filters
- `/students/:id` - Student detail page with risk context, AI output, activity timeline, and intervention actions
- `/interventions` - Intervention history and outcomes

## Risk Logic

Students are evaluated using a simple, explainable scoring model:

- Inactivity duration
- Gap between actual and expected progress
- Recent logins without lesson completion
- Time remaining in the course
- Recent intervention history to avoid repeated outreach
- Early high engagement followed by drop-off

Expected progress is calculated from each student's `enrolled_at` date and course duration, rather than from a single hard-coded cohort start date.

## Background Refresh

Risk evaluation is designed to run as a daily background process.

- A recurring Solid Queue task enqueues `DailyStudentRiskRefreshJob` at `5am` each day
- That job refreshes cached risk snapshots for active students
- For students who are flagged or whose recommendation changed, internal AI analysis is refreshed in the background
- The daily job sends an admin digest email for new or changed cases that need review
- Student-facing message generation remains admin-triggered from the student detail page
- If a snapshot is missing or invalidated by a new intervention, the UI falls back to live calculation until the next refresh runs

## Notifications

Two notification paths are supported:

- Admin notification: a daily digest email prompts the internal team to review newly flagged or changed at-risk students after the background refresh
- Student notification: once an admin approves the outreach draft and clicks `Send & Log`, the follow-up message is delivered through Action Mailer and the intervention is logged

Cached snapshot fields are stored on `students`, including:

- risk score
- risk level
- risk type
- recommended intervention
- risk reasons
- behaviour pattern
- last evaluated timestamp

## Testing

Run the test suite with:

```bash
bin/rails test
```

Current tests focus on:

- Risk scoring and timeline logic
- Student controller flows
- Intervention logging behavior

## Notes

- The current app is built for internal operations use rather than student-facing messaging delivery.
- "Send & Log" records the approved message and shows a simulated delivery popup, but does not integrate with an external email/SMS provider.
- If I had more time, I would add background jobs for AI generation, cohort-level analytics, and richer intervention effectiveness reporting.

## Future: Automated Intervention Effectiveness Tracking

Currently, intervention outcomes (Responded / Improved / No Change) are updated manually by the ops team via the Past Actions panel.

A planned improvement is to automate this using a background job:

- When a `message_sent` intervention is logged, schedule an `AutoEvaluateInterventionJob` to run ~7 days later
- The job checks whether the student's `last_active_at` or `progress_percentage` improved since the intervention date
- If activity increased → outcome = `responded`
- If progress moved → outcome = `improved`
- If no change → outcome = `no_change`
- Manual updates by the ops team before the 7-day window take precedence

This would make intervention history a reliable signal for identifying which outreach types work — and could feed into future cohort-level effectiveness reporting.

## Write-Up

- [report.md](./report.md) - short submission write-up
- [technical_report.md](./technical_report.md) - longer technical design write-up
