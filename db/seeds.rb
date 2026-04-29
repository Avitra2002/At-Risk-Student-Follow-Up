require 'csv'

seed_data_dir = Rails.root.join("db/seed_data")

puts "Clearing existing data..."
AiInsight.destroy_all
Intervention.destroy_all
ActivityLog.destroy_all
Student.destroy_all
Lesson.destroy_all
Course.destroy_all

# Reset sequences so IDs start from 1 and match the CSV foreign keys
%w[students courses activity_logs lessons interventions ai_insights].each do |table_name|
  ActiveRecord::Base.connection.execute("ALTER SEQUENCE #{table_name}_id_seq RESTART WITH 1")
end

# Courses — seeded in ID order so course_id FKs in students.csv match
puts "Seeding courses..."
courses = [
  { id: 1, name: "Introduction to Computing",       duration_days: 268 },
  { id: 2, name: "Data Analysis Fundamentals",      duration_days: 269 },
  { id: 3, name: "Web Technologies",                duration_days: 269 },
  { id: 4, name: "Software Engineering Principles", duration_days: 269 },
  { id: 5, name: "Networking Essentials",           duration_days: 269 },
  { id: 6, name: "Python for Data Science",         duration_days: 269 },
  { id: 7, name: "UX Design Fundamentals",          duration_days: 269 },
]
courses.each { |c| Course.create!(c) }

# Lessons — fake but realistic content per course
puts "Seeding lessons..."
COURSE_LESSONS = {
  1 => [ # Introduction to Computing
    "What is Computing?", "Binary and Data Representation", "How Computers Work",
    "Introduction to Programming", "Variables and Data Types", "Control Flow",
    "Functions and Scope", "Arrays and Lists", "Algorithms and Complexity",
    "Introduction to Databases", "Networking Basics", "Final Project"
  ],
  2 => [ # Data Analysis Fundamentals
    "Introduction to Data Analysis", "Data Collection Methods", "Cleaning and Preparing Data",
    "Descriptive Statistics", "Data Visualisation", "Correlation and Causation",
    "Introduction to Regression", "Working with CSV and Excel", "SQL Basics",
    "Communicating Insights", "Case Study: Real-World Dataset", "Final Project"
  ],
  3 => [ # Web Technologies
    "How the Web Works", "HTML Structure", "CSS Styling", "Responsive Design",
    "Introduction to JavaScript", "DOM Manipulation", "Forms and Validation",
    "APIs and Fetch", "Introduction to Frameworks", "Deployment Basics",
    "Accessibility", "Final Project"
  ],
  4 => [ # Software Engineering Principles
    "Software Development Lifecycle", "Requirements and Planning", "Version Control with Git",
    "Clean Code Principles", "Testing Fundamentals", "Debugging Strategies",
    "Object-Oriented Design", "Design Patterns", "Code Review Practices",
    "Agile and Scrum", "Documentation", "Final Project"
  ],
  5 => [ # Networking Essentials
    "Introduction to Networks", "OSI Model", "TCP/IP Fundamentals",
    "IP Addressing and Subnetting", "DNS and DHCP", "Routing Protocols",
    "Network Security Basics", "Firewalls and VPNs", "Wireless Networking",
    "Network Troubleshooting", "Cloud Networking", "Final Project"
  ],
  6 => [ # Python for Data Science
    "Python Basics", "Data Structures in Python", "Control Flow and Functions",
    "Working with Files", "NumPy Fundamentals", "Pandas for Data Analysis",
    "Data Visualisation with Matplotlib", "Introduction to Machine Learning",
    "Scikit-learn Basics", "Model Evaluation", "Real-World Project", "Final Project"
  ],
  7 => [ # UX Design Fundamentals
    "Introduction to UX", "User Research Methods", "Personas and User Stories",
    "Information Architecture", "Wireframing", "Prototyping",
    "Usability Testing", "Visual Design Principles", "Accessibility in UX",
    "Design Systems", "Case Study Critique", "Final Project"
  ]
}

COURSE_LESSONS.each do |course_id, titles|
  titles.each_with_index do |title, i|
    Lesson.create!(course_id: course_id, title: title, position: i + 1)
  end
end

# Students
puts "Seeding students..."
CSV.foreach(seed_data_dir.join("students.csv"), headers: true) do |row|
  Student.create!(
    name:                row["name"],
    email:               row["email"],
    course_id:           row["course_id"].to_i,
    enrolled_at:         row["enrolled_at"],
    last_active_at:      row["last_active_at"],
    progress_percentage: row["progress_percentage"].to_f,
    status:              row["status"]
  )
end

# Activity Logs — bulk insert for performance
puts "Seeding activity logs..."
type_map = ActivityLog.activity_types
batch = []
CSV.foreach(seed_data_dir.join("activity_logs.csv"), headers: true) do |row|
  batch << {
    student_id:    row["student_id"].to_i,
    activity_type: type_map[row["activity_type"]],
    created_at:    row["created_at"],
    updated_at:    row["created_at"]
  }
end
batch.each_slice(1000) { |chunk| ActivityLog.insert_all(chunk) }


puts "Syncing last_active_at from activity logs..."
ActivityLog.select("student_id, MAX(created_at) as last_activity")
           .group(:student_id)
           .each do |row|
  Student.where(id: row.student_id).update_all(last_active_at: row.last_activity)
end

# Interventions — hand-crafted to demo the tracking feature
puts "Seeding interventions..."
at_risk = Student.active.order(:last_active_at).first(5)

interventions = [
  { action_type: :message_sent,    outcome: :responded,  notes: "Sent check-in email after 14 days inactive.",         ai_message_used: "Hi, we noticed you haven't logged in recently. Would a catch-up plan help?",    created_at: 10.days.ago },
  { action_type: :message_sent,    outcome: :no_change,  notes: "Followed up on low progress at week 4.",               ai_message_used: "Hi, you're making progress but we think a short study plan could help you catch up.", created_at: 7.days.ago  },
  { action_type: :plan_shared,     outcome: :improved,   notes: "Shared a 2-week catch-up plan after missed sessions.", ai_message_used: nil,                                                                               created_at: 5.days.ago  },
  { action_type: :call_scheduled,  outcome: :pending,    notes: "Scheduled a call to discuss course difficulties.",     ai_message_used: nil,                                                                               created_at: 2.days.ago  },
  { action_type: :flagged_for_review, outcome: :pending,  notes: "Flagged for manual review after no response to previous outreach.", ai_message_used: nil,                                                          created_at: 1.day.ago   },
]

at_risk.each_with_index do |student, i|
  Intervention.create!(interventions[i].merge(student_id: student.id))
end

puts "Refreshing cached risk snapshots..."
Student.find_each(&:refresh_risk_snapshot!)

puts "Done!"
puts "  Courses:       #{Course.count}"
puts "  Students:      #{Student.count}"
puts "  Activity logs: #{ActivityLog.count}"
puts "  Interventions: #{Intervention.count}"
