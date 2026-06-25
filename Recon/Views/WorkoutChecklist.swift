import SwiftData
import SwiftUI

struct WorkoutChecklist: View {
    @Environment(\.modelContext) private var modelContext
    var prescription: WorkoutPrescription
    var completions: [WorkoutCompletion]
    var profile: ProfileSnapshot?

    var body: some View {
        VStack(spacing: 10) {
            ForEach(prescription.items) { item in
                WorkoutChecklistRow(
                    item: item,
                    exercise: ExerciseCatalogService.displayExercise(for: item, profile: profile),
                    statusButtons: { statusButtons(for: item) }
                )
            }
        }
    }

    private func statusButtons(for item: WorkoutItem) -> some View {
        HStack(spacing: 6) {
            Button {
                mark(item, as: .done)
            } label: {
                Image(systemName: status(for: item) == .done ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .tint(.green)
            .accessibilityLabel("Mark \(item.title) done")

            Button {
                mark(item, as: .missed)
            } label: {
                Image(systemName: status(for: item) == .missed ? "xmark.circle.fill" : "xmark.circle")
            }
            .tint(.red)
            .accessibilityLabel("Mark \(item.title) missed")
        }
        .buttonStyle(.borderless)
        .font(.title3)
    }

    private func status(for item: WorkoutItem) -> WorkoutCompletionStatus? {
        completions.first {
            $0.itemID == item.id && DateHelpers.isSameDay($0.date, prescription.date)
        }?.status
    }

    private func mark(_ item: WorkoutItem, as status: WorkoutCompletionStatus) {
        completions
            .filter { $0.itemID == item.id && DateHelpers.isSameDay($0.date, prescription.date) }
            .forEach(modelContext.delete)

        modelContext.insert(
            WorkoutCompletion(
                date: prescription.date,
                itemID: item.id,
                workoutTitle: prescription.title,
                itemTitle: item.title,
                status: status
            )
        )
    }
}

private struct WorkoutChecklistRow<StatusButtons: View>: View {
    var item: WorkoutItem
    var exercise: CatalogExercise?
    @ViewBuilder var statusButtons: () -> StatusButtons

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink {
                WorkoutItemDetailView(item: item, exercise: exercise)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    thumbnail

                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(item.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let exercise, exercise.name != item.title {
                            Text(exercise.name)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            statusButtons()
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let exercise {
            ExerciseImageView(exercise: exercise)
                .frame(width: 96, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(.black.opacity(0.08), lineWidth: 1)
                )
                .accessibilityLabel("\(item.title) demonstration image")
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.background.secondary)
                Image(systemName: fallbackSystemImage)
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 96, height: 74)
            .accessibilityHidden(true)
        }
    }

    private var fallbackSystemImage: String {
        switch item.category {
        case "Cardio", "Activity": "figure.walk"
        case "Core": "figure.core.training"
        case "Recovery": "figure.cooldown"
        default: "figure.strengthtraining.traditional"
        }
    }
}

private struct WorkoutItemDetailView: View {
    var item: WorkoutItem
    var exercise: CatalogExercise?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                media

                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title)
                        .font(.title.bold())
                    Text(item.detail)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("\(item.category) - \(item.estimatedMinutes) min")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let exercise {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(exercise.name)
                            .font(.headline)
                        if !exercise.primaryMuscles.isEmpty {
                            Text(exercise.primaryMuscles.joined(separator: ", "))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Instructions")
                            .font(.headline)
                        Text(exercise.instructions)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(16)
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var media: some View {
        if let exercise {
            TabView {
                ForEach(imageNames(for: exercise), id: \.self) { imageName in
                    ExerciseImageView(imageName: imageName, fallbackURLs: exercise.imageURLs)
                        .scaledToFit()
                        .padding(8)
                }
            }
            .frame(height: 300)
            .tabViewStyle(.page)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.background.secondary)
                Image(systemName: fallbackSystemImage)
                    .font(.system(size: 54))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 220)
        }
    }

    private func imageNames(for exercise: CatalogExercise) -> [String] {
        exercise.localImageNames.isEmpty ? exercise.imageURLs : exercise.localImageNames
    }

    private var fallbackSystemImage: String {
        switch item.category {
        case "Cardio", "Activity": "figure.walk"
        case "Core": "figure.core.training"
        case "Recovery": "figure.cooldown"
        default: "figure.strengthtraining.traditional"
        }
    }
}
