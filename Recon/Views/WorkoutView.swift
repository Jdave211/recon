import SwiftData
import SwiftUI

struct WorkoutView: View {
    @Bindable var profile: UserProfile
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]

    private var prescription: WorkoutPrescription {
        WorkoutPlanner.prescription(profile: profile.snapshot)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MetricCard(title: "Prescription", value: prescription.title, footnote: prescription.focus)

                    WorkoutChecklist(prescription: prescription, completions: completions, profile: profile.snapshot)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recent activity")
                            .font(.headline)
                        let recent = completions.prefix(8)
                        if recent.isEmpty {
                            EmptyState(systemImage: "checklist", title: "No workout signals yet", message: "Tick or X prescribed items so Recon can adapt guidance.")
                        } else {
                            ForEach(Array(recent), id: \.id) { completion in
                                HStack {
                                    Image(systemName: completion.status == .done ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .foregroundStyle(completion.status == .done ? .green : .red)
                                    Text(completion.itemTitle)
                                    Spacer()
                                    Text(completion.completedAt, style: .date)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                    .padding(16)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(16)
            }
            .navigationTitle("Workout")
        }
    }
}
