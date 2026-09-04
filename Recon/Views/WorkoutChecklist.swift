import Combine
import SwiftData
import SwiftUI

struct WorkoutChecklist: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var sessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @Query private var substitutionPreferences: [ExerciseSubstitutionPreference]
    @State private var feedbackTrigger = 0
    @State private var selectedSetItem: WorkoutItem?
    @State private var saveErrorMessage: String?
    var prescription: WorkoutPrescription
    var completions: [WorkoutCompletion]
    var profile: ProfileSnapshot?
    var isReadOnly = false

    var body: some View {
        VStack(spacing: 10) {
            ForEach(prescription.items) { item in
                WorkoutChecklistRow(
                    item: item,
                    exercise: item.supportsExerciseDemo
                        ? ExerciseCatalogService.displayExercise(for: item, profile: profile)
                        : nil,
                    substitutionMenu: { substitutionMenu(for: item) },
                    statusButtons: { statusButtons(for: item) }
                )
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: feedbackTrigger)
        .sheet(item: $selectedSetItem) { item in
            WorkoutSetLoggerView(
                item: item,
                prescription: prescription,
                completions: completions,
                sessions: sessions,
                exerciseLogs: exerciseLogs,
                setLogs: setLogs
            )
        }
        .alert("Could not update workout", isPresented: Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { saveErrorMessage = nil }
        } message: {
            Text(saveErrorMessage ?? "Try again.")
        }
        .task {
            guard !isReadOnly,
                  ProcessInfo.processInfo.arguments.contains("-reconSetLogger"),
                  selectedSetItem == nil else { return }
            selectedSetItem = prescription.items.first(where: \.supportsSetLogging)
        }
    }

    @ViewBuilder
    private func substitutionMenu(for item: WorkoutItem) -> some View {
        if let profile, item.supportsSetLogging {
            let originalID = substitutionPreferences.first(where: { $0.replacementExerciseID == item.id })?.originalExerciseID ?? item.id
            let alternatives = ExerciseCatalogService.substitutions(for: item, profile: profile)
            Menu {
                if originalID != item.id {
                    Button("Use Recon pick") { clearSubstitution(originalID: originalID) }
                }
                ForEach(alternatives) { alternative in
                    Button(alternative.name) {
                        saveSubstitution(originalID: originalID, replacementID: alternative.id)
                    }
                }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Substitute \(item.title)")
        }
    }

    private func saveSubstitution(originalID: String, replacementID: String) {
        if let existing = substitutionPreferences.first(where: { $0.originalExerciseID == originalID }) {
            existing.replacementExerciseID = replacementID
            existing.updatedAt = .now
            existing.useCount += 1
        } else {
            modelContext.insert(ExerciseSubstitutionPreference(originalExerciseID: originalID, replacementExerciseID: replacementID))
        }
    }

    private func clearSubstitution(originalID: String) {
        substitutionPreferences.filter { $0.originalExerciseID == originalID }.forEach(modelContext.delete)
    }

    @ViewBuilder
    private func statusButtons(for item: WorkoutItem) -> some View {
        if isReadOnly {
            readOnlyStatus(for: item)
        } else {
            editableStatusButtons(for: item)
        }
    }

    private func editableStatusButtons(for item: WorkoutItem) -> some View {
        HStack(spacing: 4) {
            if item.supportsSetLogging {
                Button {
                    feedbackTrigger += 1
                    selectedSetItem = item
                } label: {
                    Label(status(for: item) == .done ? "LOGGED" : "LOG SETS", systemImage: status(for: item) == .done ? "checkmark.circle.fill" : "list.number")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(status(for: item) == .done ? Color.green : ReconMainChrome.primary)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .overlay {
                            Capsule().stroke(status(for: item) == .done ? Color.green.opacity(0.45) : ReconTheme.stroke, lineWidth: 1)
                        }
                }
                .accessibilityLabel("Log sets for \(item.title)")
            } else {
                Button {
                    mark(item, as: .done)
                } label: {
                    Image(systemName: status(for: item) == .done ? "checkmark.circle.fill" : "checkmark.circle")
                        .frame(width: 44, height: 44)
                        .background(.green.opacity(status(for: item) == .done ? 0.14 : 0), in: Circle())
                }
                .tint(.green)
                .accessibilityLabel("Mark \(item.title) done")
            }

            Button {
                mark(item, as: .missed)
            } label: {
                Image(systemName: status(for: item) == .missed ? "xmark.circle.fill" : "xmark.circle")
                    .frame(width: 44, height: 44)
                    .background(.red.opacity(status(for: item) == .missed ? 0.14 : 0), in: Circle())
            }
            .tint(.red)
            .accessibilityLabel("Mark \(item.title) missed")
        }
        .buttonStyle(.plain)
        .font(.system(size: 16, weight: .medium))
    }

    private func readOnlyStatus(for item: WorkoutItem) -> some View {
        let itemStatus = status(for: item)
        return Label(
            itemStatus == .done ? "Logged" : itemStatus == .missed ? "Missed" : "Not logged",
            systemImage: itemStatus == .done ? "checkmark.circle.fill" : itemStatus == .missed ? "xmark.circle.fill" : "lock.fill"
        )
        .font(.caption.weight(.bold))
        .foregroundStyle(itemStatus == .done ? Color.green : itemStatus == .missed ? Color.red : Color.secondary)
        .frame(minHeight: 44)
    }

    private func status(for item: WorkoutItem) -> WorkoutCompletionStatus? {
        completions.first {
            $0.itemID == item.id && DateHelpers.isSameDay($0.date, prescription.date)
        }?.status
    }

    private func mark(_ item: WorkoutItem, as status: WorkoutCompletionStatus) {
        feedbackTrigger += 1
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

        let resolvedIDs = Set(
            completions
                .filter { DateHelpers.isSameDay($0.date, prescription.date) }
                .map(\.itemID)
        ).union([item.id])
        if Set(prescription.items.map(\.id)).isSubset(of: resolvedIDs),
           let session = sessions.first(where: { DateHelpers.isSameDay($0.date, prescription.date) }) {
            session.completedAt = .now
        }
        do {
            try modelContext.save()
        } catch {
            saveErrorMessage = "Your change was not saved. Try again before leaving this workout."
        }
    }
}

private struct WorkoutSetLoggerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var achievements: [ProgressAchievement]

    var item: WorkoutItem
    var prescription: WorkoutPrescription
    var completions: [WorkoutCompletion]
    var sessions: [WorkoutSessionLog]
    var exerciseLogs: [ExercisePerformanceLog]
    var setLogs: [WorkoutSetLog]

    @State private var drafts: [WorkoutSetDraft]
    @State private var restSecondsRemaining = 0
    @State private var restTimerIsRunning = false
    @State private var saveErrorMessage: String?
    @FocusState private var focusedField: SetEntryField?
    private let restTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(
        item: WorkoutItem,
        prescription: WorkoutPrescription,
        completions: [WorkoutCompletion],
        sessions: [WorkoutSessionLog],
        exerciseLogs: [ExercisePerformanceLog],
        setLogs: [WorkoutSetLog]
    ) {
        self.item = item
        self.prescription = prescription
        self.completions = completions
        self.sessions = sessions
        self.exerciseLogs = exerciseLogs
        self.setLogs = setLogs

        let currentSession = sessions.first {
            $0.prescriptionID == prescription.id && Calendar.current.isDate($0.date, inSameDayAs: prescription.date)
        }
        let currentExercise = currentSession.flatMap { session in
            exerciseLogs.first { $0.sessionID == session.id && $0.itemID == item.id }
        }
        let currentSets = currentExercise.map { exercise in
            setLogs.filter { $0.exerciseLogID == exercise.id }.sorted { $0.setIndex < $1.setIndex }
        } ?? []

        let priorSessions = sessions
            .filter { $0.date < Calendar.current.startOfDay(for: prescription.date) }
            .sorted { $0.date > $1.date }
        let previousExercise = priorSessions.lazy.compactMap { session in
            exerciseLogs.first { $0.sessionID == session.id && $0.itemID == item.id && $0.status == .done }
        }.first
        let previousSets = previousExercise.map { exercise in
            setLogs.filter { $0.exerciseLogID == exercise.id }.sorted { $0.setIndex < $1.setIndex }
        } ?? []
        let suggestion = TrainingProgressionEngine.suggestion(
            for: item,
            sessions: sessions,
            exercises: exerciseLogs,
            sets: setLogs
        )
        let sourceSets = currentSets.isEmpty ? previousSets : currentSets
        let count = max(item.prescribedSets ?? sourceSets.count, 1)
        let suggestedLoad = suggestion.suggestedLoadPounds ?? sourceSets.first?.loadPounds ?? 0
        _drafts = State(initialValue: (0..<count).map { index in
            let source = sourceSets.indices.contains(index) ? sourceSets[index] : nil
            return WorkoutSetDraft(
                setIndex: index,
                reps: source?.reps ?? item.minimumReps ?? 0,
                loadPounds: currentSets.isEmpty ? suggestedLoad : (source?.loadPounds ?? suggestedLoad)
            )
        })
    }

    private var suggestion: ProgressionSuggestion {
        TrainingProgressionEngine.suggestion(
            for: item,
            sessions: sessions,
            exercises: exerciseLogs,
            sets: setLogs
        )
    }

    private var canSave: Bool {
        !drafts.isEmpty && drafts.allSatisfy { $0.reps > 0 && $0.loadPounds >= 0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title)
                            .font(.system(size: 28, weight: .bold))
                        Text("\(item.prescribedSets ?? 0) sets  •  \(item.minimumReps ?? 0)-\(item.maximumReps ?? 0) reps")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: suggestion.kind == .addLoad ? "arrow.up.circle.fill" : "scope")
                            .foregroundStyle(ReconTheme.accentBright)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(suggestion.title)
                                .font(.subheadline.weight(.bold))
                            Text(suggestion.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Divider() }

                    HStack(spacing: 8) {
                        Label(restTimerIsRunning ? restTimeLabel : "Rest timer", systemImage: "timer")
                            .font(.subheadline.monospacedDigit().weight(.bold))
                        Spacer()
                        ForEach([60, 90, 120], id: \.self) { seconds in
                            Button("\(seconds)") { startRestTimer(seconds) }
                                .font(.caption.weight(.bold))
                                .frame(minWidth: 42, minHeight: 38)
                                .overlay { RoundedRectangle(cornerRadius: 6).stroke(ReconTheme.stroke) }
                        }
                    }

                    HStack {
                        Text("SET")
                            .frame(width: 40, alignment: .leading)
                        Text("REPS")
                            .frame(maxWidth: .infinity)
                        Text(item.loadBasis == .perHand ? "LB / HAND" : "LOAD LB")
                            .frame(maxWidth: .infinity)
                    }
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)

                    ForEach(drafts.indices, id: \.self) { index in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.headline.monospacedDigit())
                                .frame(width: 40, alignment: .leading)
                            TextField("0", value: $drafts[index].reps, format: .number)
                                .keyboardType(.numberPad)
                                .focused($focusedField, equals: .reps(index))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReconTheme.stroke) }
                            TextField("0", value: $drafts[index].loadPounds, format: .number.precision(.fractionLength(0...1)))
                                .keyboardType(.decimalPad)
                                .focused($focusedField, equals: .load(index))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReconTheme.stroke) }
                                .disabled(item.loadBasis == .bodyweight)
                                .opacity(item.loadBasis == .bodyweight ? 0.45 : 1)

                            Button {
                                copyPreviousSet(to: index)
                            } label: {
                                Image(systemName: "arrow.down.doc")
                                    .frame(width: 40, height: 46)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(index == 0 ? Color.secondary.opacity(0.35) : ReconMainChrome.primary)
                            .disabled(index == 0)
                            .accessibilityLabel("Copy previous set")
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            removeSet()
                        } label: {
                            Label("Remove set", systemImage: "minus")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(drafts.count <= 1)

                        Button {
                            addSet()
                        } label: {
                            Label("Add set", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.bold))
                    .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReconTheme.stroke) }

                    Button {
                        save()
                    } label: {
                        Label("Save working sets", systemImage: "checkmark")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.45)
                }
                .padding(20)
            }
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .preferredColorScheme(.dark)
        .alert("Could not save sets", isPresented: Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { saveErrorMessage = nil }
        } message: {
            Text(saveErrorMessage ?? "Try again.")
        }
        .onReceive(restTimer) { _ in
            guard restTimerIsRunning else { return }
            if restSecondsRemaining > 1 {
                restSecondsRemaining -= 1
            } else {
                restSecondsRemaining = 0
                restTimerIsRunning = false
            }
        }
    }

    private var restTimeLabel: String {
        String(format: "%d:%02d", restSecondsRemaining / 60, restSecondsRemaining % 60)
    }

    private func startRestTimer(_ seconds: Int) {
        restSecondsRemaining = seconds
        restTimerIsRunning = true
    }

    private func copyPreviousSet(to index: Int) {
        guard index > 0, drafts.indices.contains(index), drafts.indices.contains(index - 1) else { return }
        drafts[index].reps = drafts[index - 1].reps
        drafts[index].loadPounds = drafts[index - 1].loadPounds
    }

    private func addSet() {
        let source = drafts.last ?? WorkoutSetDraft(
            setIndex: 0,
            reps: item.minimumReps ?? 0,
            loadPounds: 0
        )
        drafts.append(
            WorkoutSetDraft(
                setIndex: drafts.count,
                reps: source.reps,
                loadPounds: source.loadPounds
            )
        )
    }

    private func removeSet() {
        guard drafts.count > 1 else { return }
        drafts.removeLast()
    }

    private func save() {
        let session = sessions.first {
            $0.prescriptionID == prescription.id && Calendar.current.isDate($0.date, inSameDayAs: prescription.date)
        } ?? WorkoutSessionLog(date: prescription.date, prescriptionID: prescription.id, title: prescription.title)
        if !sessions.contains(where: { $0.id == session.id }) {
            modelContext.insert(session)
        }

        if let existing = exerciseLogs.first(where: { $0.sessionID == session.id && $0.itemID == item.id }) {
            setLogs.filter { $0.exerciseLogID == existing.id }.forEach(modelContext.delete)
            modelContext.delete(existing)
        }

        let exercise = ExercisePerformanceLog(
            sessionID: session.id,
            item: item,
            itemOrder: prescription.items.firstIndex(where: { $0.id == item.id }) ?? 0
        )
        modelContext.insert(exercise)
        let newSets = drafts.map {
            WorkoutSetLog(
                exerciseLogID: exercise.id,
                setIndex: $0.setIndex,
                reps: $0.reps,
                loadPounds: item.loadBasis == .bodyweight ? 0 : $0.loadPounds
            )
        }
        newSets.forEach(modelContext.insert)

        completions
            .filter { $0.itemID == item.id && DateHelpers.isSameDay($0.date, prescription.date) }
            .forEach(modelContext.delete)
        modelContext.insert(
            WorkoutCompletion(
                date: prescription.date,
                itemID: item.id,
                workoutTitle: prescription.title,
                itemTitle: item.title,
                status: .done
            )
        )

        let resolvedIDs = Set(
            completions
                .filter { DateHelpers.isSameDay($0.date, prescription.date) }
                .map(\.itemID)
        ).union([item.id])
        if Set(prescription.items.map(\.id)).isSubset(of: resolvedIDs) {
            session.completedAt = .now
        }

        awardPersonalRecordIfNeeded(newSets: newSets)
        do {
            try modelContext.save()
            focusedField = nil
            dismiss()
        } catch {
            saveErrorMessage = "Your working sets are still on this screen. Check them and try saving again."
        }
    }

    private func awardPersonalRecordIfNeeded(newSets: [WorkoutSetLog]) {
        let previousBest = exerciseLogs
            .filter { $0.itemID == item.id }
            .flatMap { exercise in setLogs.filter { $0.exerciseLogID == exercise.id } }
            .compactMap(TrainingProgressionEngine.estimatedOneRepMax)
            .max() ?? 0
        let newBest = newSets.compactMap(TrainingProgressionEngine.estimatedOneRepMax).max() ?? 0
        guard newBest > previousBest + 0.01 else { return }
        let key = "pr-\(item.id)-\(Int(newBest.rounded()))"
        guard !achievements.contains(where: { $0.key == key }) else { return }
        modelContext.insert(ProgressAchievement(key: key, points: 15))
    }
}

private struct WorkoutSetDraft: Identifiable {
    var setIndex: Int
    var reps: Int
    var loadPounds: Double

    var id: Int { setIndex }
}

private enum SetEntryField: Hashable {
    case reps(Int)
    case load(Int)
}

private struct WorkoutChecklistRow<SubstitutionMenu: View, StatusButtons: View>: View {
    var item: WorkoutItem
    var exercise: CatalogExercise?
    @ViewBuilder var substitutionMenu: () -> SubstitutionMenu
    @ViewBuilder var statusButtons: () -> StatusButtons

    var body: some View {
        VStack(spacing: 6) {
            NavigationLink {
                WorkoutItemDetailView(item: item, exercise: exercise)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    thumbnail

                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(2)
                        Text(item.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let exercise, exercise.name != item.title {
                            Text(exercise.name)
                                .font(.system(size: 9))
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

            HStack {
                Text("\(item.estimatedMinutes) min")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                substitutionMenu()
                statusButtons()
            }
            .frame(minHeight: 44)
        }
        .padding(10)
        .reconCard(color: ReconMainChrome.card)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let exercise {
            ExerciseImageView(exercise: exercise)
                .frame(width: 70, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(.black.opacity(0.08), lineWidth: 1)
                )
                .accessibilityLabel("\(item.title) demonstration image")
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(ReconMainChrome.card)
                Image(systemName: fallbackSystemImage)
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 56, height: 56)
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

private extension WorkoutItem {
    var supportsExerciseDemo: Bool {
        !["Cardio", "Activity", "Recovery"].contains(category)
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
                    .reconCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Instructions")
                            .font(.headline)
                        Text(exercise.instructions)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .reconCard()
                }
            }
            .padding(16)
        }
        .background(ReconMainChrome.canvas.ignoresSafeArea())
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
            .reconCard()
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(ReconMainChrome.card)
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
