#if DEBUG
import SwiftUI

/// A read-only presentation of generated audit fixtures; never enters account storage.
struct PlanSampleGallery: View {
    @Environment(\.dismiss) private var dismiss
    @State private var samples: [PlanAuditSample] = []
    @State private var selectedID = "cut-five-days"
    @State private var week = 1
    @State private var day = 0
    @State private var nutritionDay = "average"
    @State private var loadError: String?

    private var selected: PlanAuditSample? { samples.first { $0.id == selectedID } ?? samples.first }

    var body: some View {
        NavigationStack {
            Group {
                if let sample = selected {
                    content(sample)
                } else if let loadError {
                    ContentUnavailableView("Samples unavailable", systemImage: "doc.text.magnifyingglass", description: Text(loadError))
                } else {
                    ProgressView("Loading sample plans")
                }
            }
            .navigationTitle("Plan samples")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .task {
            do {
                guard let url = Bundle.main.url(forResource: "plan-audit-samples", withExtension: "json") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                samples = try decoder.decode([PlanAuditSample].self, from: Data(contentsOf: url))
                UserDefaults.standard.set("visible: \(samples.count) samples", forKey: "recon.planSamplesDiagnostic")
            } catch {
                loadError = "The sample file could not be loaded."
                UserDefaults.standard.set("failed: \(String(describing: type(of: error)))", forKey: "recon.planSamplesDiagnostic")
            }
        }
        .onChange(of: selectedID) { _, _ in week = 1; day = 0 }
    }

    private func content(_ sample: PlanAuditSample) -> some View {
        List {
            Section {
                Picker("Sample profile", selection: $selectedID) {
                    ForEach(samples) { Text($0.title).tag($0.id) }
                }
                Text(sample.subtitle).font(.subheadline).foregroundStyle(.secondary)
                Text("Fictional sample · your own plan stays active")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Plan assessment") {
                Text("\(sample.program.splitName) · \(sample.program.trainingWeekdays.count) days/week · \(sample.program.durationWeeks) weeks")
                    .font(.headline)
                ForEach(sample.assessment, id: \.self) { Text($0).font(.subheadline) }
            }
            Section("Nutrition") {
                Picker("Day", selection: $nutritionDay) {
                    Text("Average").tag("average")
                    Text("Training").tag("trainingDay")
                    Text("Rest").tag("restDay")
                }.pickerStyle(.segmented)
                let macros = sample.nutrition[nutritionDay] ?? sample.nutrition["average"]
                if let macros {
                    HStack {
                        metric("kcal", macros.calories)
                        metric("protein g", macros.proteinGrams)
                        metric("carbs g", macros.carbsGrams)
                        metric("fat g", macros.fatGrams)
                    }.padding(.vertical, 5)
                }
                Text(sample.nutritionSummary).font(.footnote).foregroundStyle(.secondary)
            }
            Section("Explore the workouts") {
                Stepper("Week \(week) of \(sample.program.durationWeeks)", value: $week, in: 1...sample.program.durationWeeks)
                if let block = sample.program.block(forWeek: week) {
                    Text(block.title + " · " + block.focus).font(.footnote).foregroundStyle(.secondary)
                }
                Picker("Training day", selection: $day) {
                    ForEach(sample.program.trainingWeekdays.indices, id: \.self) { index in
                        Text(dayName(sample.program.trainingWeekdays[index])).tag(index)
                    }
                }.pickerStyle(.segmented)
                let sessions = sample.program.sessions(forWeek: week)
                if sessions.indices.contains(day), sample.rendered.indices.contains(week - 1), sample.rendered[week - 1].indices.contains(day) {
                    let items = sample.rendered[week - 1][day]
                    Text(sessions[day].title).font(.headline)
                    Text("About \(5 + items.reduce(0) { $0 + $1.estimatedMinutes }) min including warm-up · \(sample.budgetMinutes)-min budget")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.title).font(.subheadline.weight(.semibold))
                            Text(item.prescriptionSummary()).font(.subheadline).foregroundStyle(.mint)
                            Text("Rest \(item.recommendedRestSeconds)s · \(item.targetRepsInReserve ?? 3) reps in reserve")
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 5)
                    }
                }
            }
            Section("Progression at a glance") {
                Text("First lift on the selected day. Forecasts can hold steady or ease during recovery; completed workouts refine the next targets.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Array(Set([1, min(4, sample.program.durationWeeks), min(8, sample.program.durationWeeks), sample.program.durationWeeks])).sorted(), id: \.self) { index in
                    if sample.rendered.indices.contains(index - 1), sample.rendered[index - 1].indices.contains(day), let item = sample.rendered[index - 1][day].first {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Week \(index) · \(item.title)").font(.caption).foregroundStyle(.secondary)
                            Text(item.prescriptionSummary()).font(.subheadline.monospacedDigit())
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("planSampleGallery")
    }

    private func metric(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 3) {
            Text(value, format: .number).font(.headline.monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    private func dayName(_ weekday: Int) -> String {
        Calendar.current.shortWeekdaySymbols[min(max(weekday - 1, 0), 6)]
    }
}

struct PlanAuditSample: Decodable, Identifiable {
    struct Macros: Decodable {
        let calories: Int
        let proteinGrams: Int
        let carbsGrams: Int
        let fatGrams: Int
    }
    let id: String
    let title: String
    let subtitle: String
    let assessment: [String]
    let nutrition: [String: Macros]
    let nutritionSummary: String
    let budgetMinutes: Int
    let program: GeneratedWorkoutProgram
    let rendered: [[[WorkoutItem]]]
}
#endif
