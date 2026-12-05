import Combine
import SwiftData
import SwiftUI

struct WorkoutChecklist: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var sessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @State private var feedbackTrigger = 0
    @State private var selectedSetItem: WorkoutItem?
    @State private var selectedDetailItem: WorkoutItem?
    @State private var saveErrorMessage: String?
    var prescription: WorkoutPrescription
    var completions: [WorkoutCompletion]
    var profile: ProfileSnapshot?
    var isReadOnly = false
    var showSwap: ((WorkoutItem) -> Void)? = nil

    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(prescription.items.enumerated()), id: \.element.id) { index, item in
                WorkoutChecklistRow(number: index + 1, item: item,
                    exercise: item.supportsExerciseDemo ? ExerciseCatalogService.displayExercise(for: item, profile: profile) : nil,
                    isComplete: status(for: item) == .done, isReadOnly: isReadOnly,
                    showDetails: { selectedDetailItem = item },
                    showSwap: showSwap.map { callback in { callback(item) } },
                    toggleCompletion: { toggle(item) },
                    actions: {
                        if item.supportsSetLogging {
                            Button("Log working sets", systemImage: "list.number") { selectedSetItem = item }
                        }
                    })
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: feedbackTrigger)
        .sheet(item: $selectedDetailItem) { item in
            WorkoutExerciseDetailSheet(item: item, profile: profile)
        }
        .sheet(item: $selectedSetItem) { item in
            WorkoutSetLoggerView(item: item, prescription: prescription, completions: completions,
                sessions: sessions, exerciseLogs: exerciseLogs, setLogs: setLogs)
        }
        .alert("Couldn't save your change", isPresented: Binding(
            get: { saveErrorMessage != nil }, set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("Close", role: .cancel) { saveErrorMessage = nil }
        } message: { Text(saveErrorMessage ?? "") }
        .task {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-reconExerciseDetails") {
                selectedDetailItem = prescription.items.first
            }
            guard !isReadOnly, ProcessInfo.processInfo.arguments.contains("-reconSetLogger"), selectedSetItem == nil else { return }
            selectedSetItem = prescription.items.first(where: \.supportsSetLogging)
#endif
        }
    }

    private func status(for item: WorkoutItem) -> WorkoutCompletionStatus? {
        completions.first { $0.itemID == item.id && DateHelpers.isSameDay($0.date, prescription.date) }?.status
    }

    private func toggle(_ item: WorkoutItem) {
        guard !isReadOnly else { return }
        do {
            try WorkoutSessionRecorder(context: modelContext).setCompletion([item], complete: status(for: item) != .done, in: prescription)
            feedbackTrigger += 1
        } catch { saveErrorMessage = "Your change wasn't saved. Tap the checkbox again to retry." }
    }
}

private struct WorkoutSetLoggerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var achievements: [ProgressAchievement]
    @AppStorage("recon.weightUnit") private var weightUnitRaw = "us"

    var item: WorkoutItem
    var prescription: WorkoutPrescription
    var completions: [WorkoutCompletion]
    var sessions: [WorkoutSessionLog]
    var exerciseLogs: [ExercisePerformanceLog]
    var setLogs: [WorkoutSetLog]

    @State private var drafts: [WorkoutSetDraft]
    @State private var reportedRepsInReserve: Int?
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
        _reportedRepsInReserve = State(initialValue: currentExercise?.reportedRepsInReserve)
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
            sessions: priorSessions,
            exercises: exerciseLogs,
            sets: setLogs
        )
        let sourceSets = currentSets.isEmpty ? previousSets : currentSets
        let count = max(item.prescribedSets ?? sourceSets.count, 1)
        let suggestedLoad = suggestion.suggestedLoadPounds ?? item.startingLoadPounds ?? 0
        _drafts = State(initialValue: (0..<count).map { index in
            let source = sourceSets.indices.contains(index) ? sourceSets[index] : nil
            return WorkoutSetDraft(
                setIndex: index,
                reps: currentSets.isEmpty ? (suggestion.suggestedReps ?? item.prescribedReps ?? 0) : (source?.reps ?? item.prescribedReps ?? 0),
                loadPounds: currentSets.isEmpty ? suggestedLoad : (source?.loadPounds ?? suggestedLoad)
            )
        })
    }

    private var suggestion: ProgressionSuggestion {
        TrainingProgressionEngine.suggestion(
            for: item,
            sessions: sessions.filter { $0.date < Calendar.current.startOfDay(for: prescription.date) },
            exercises: exerciseLogs,
            sets: setLogs
        )
    }

    private var canSave: Bool {
        !drafts.isEmpty && drafts.allSatisfy { $0.reps > 0 && $0.loadPounds.isFinite && (item.loadBasis == .bodyweight ? $0.loadPounds == 0 : $0.loadPounds > 0) }
    }

    private var weightUnit: WorkoutWeightUnit { WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds }

    private var suggestionTitle: String {
        guard let load = suggestion.suggestedLoadPounds, item.loadBasis != .bodyweight else { return suggestion.title }
        let prefix = suggestion.kind == .establishBaseline ? "Start at " : suggestion.kind == .addLoad ? "Move up to " : suggestion.kind == .deload ? "Reset to " : "Use "
        return prefix + weightUnit.label(load, basis: item.loadBasis)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title)
                            .font(.system(size: 28, weight: .bold))
                        Text("\(item.prescribedSets ?? 0) sets  •  \(suggestion.suggestedReps ?? item.prescribedReps ?? 0) reps")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: suggestion.kind == .addLoad ? "arrow.up.circle.fill" : "scope")
                            .foregroundStyle(ReconTheme.accentBright)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(suggestionTitle)
                                .font(.subheadline.weight(.bold))
                            Text(suggestion.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Divider() }

                    HStack(spacing: 8) {
                        Label(restTimerIsRunning ? restTimeLabel : "Rest \(item.recommendedRestSeconds)s", systemImage: "timer")
                            .font(.subheadline.monospacedDigit().weight(.bold))
                        Spacer()
                        ForEach(Array(Set([90, 120, item.recommendedRestSeconds])).sorted(), id: \.self) { seconds in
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
                        Text(item.loadBasis == .bodyweight ? "BODYWEIGHT" : item.loadBasis == .perHand ? "\(weightUnit.symbol.uppercased()) / HAND" : "TOTAL \(weightUnit.symbol.uppercased())")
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
                            TextField("0", value: Binding(
                                get: { weightUnit.displayed(drafts[index].loadPounds) },
                                set: { drafts[index].loadPounds = weightUnit.pounds(from: $0) }
                            ), format: .number.precision(.fractionLength(0...1)))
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

                    VStack(alignment: .leading, spacing: 6) {
                        Text("How many more clean reps could you have done on your hardest set?")
                            .font(.subheadline.weight(.semibold))
                        Picker("Reps left", selection: $reportedRepsInReserve) {
                            Text("Not sure").tag(Int?.none)
                            ForEach(0...5, id: \.self) { reps in
                                Text(reps == 5 ? "5+" : "\(reps)").tag(Optional(reps))
                            }
                        }
                        .pickerStyle(.menu)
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
        exercise.reportedRepsInReserve = reportedRepsInReserve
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

        awardPersonalRecordIfNeeded(newSets: newSets)
        do {
            try WorkoutSessionRecorder(context: modelContext).setCompletion([item], complete: true, in: prescription)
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

private struct WorkoutChecklistRow<Actions: View>: View {
    @AppStorage("recon.weightUnit") private var weightUnitRaw = "us"
    var number: Int
    var item: WorkoutItem
    var exercise: CatalogExercise?
    var isComplete: Bool
    var isReadOnly: Bool
    var showDetails: () -> Void
    var showSwap: (() -> Void)?
    var toggleCompletion: () -> Void
    @ViewBuilder var actions: () -> Actions

    private var loadLabel: String? {
        guard item.supportsSetLogging else { return nil }
        if item.loadBasis == .bodyweight { return "Bodyweight" }
        guard let load = item.workingLoadPounds ?? item.startingLoadPounds else { return nil }
        let unit = WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds
        return "\(unit.label(load, basis: item.loadBasis))\(item.isEstimatedLoad == false ? "" : item.forecastWeek != nil ? " · planned" : " · est.")"
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: showDetails) {
                HStack(spacing: 12) {
                    Color.clear
                        .frame(width: 100)
                        .overlay {
                            GeometryReader { geometry in
                                Group {
                                    if let exercise {
                                        ExerciseImageView(exercise: exercise)
                                    } else {
                                        Image(systemName: CalendarActivityKind.kind(for: item).symbol)
                                            .font(.largeTitle)
                                            .foregroundStyle(ReconMainChrome.secondary)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .background(ReconMainChrome.canvas)
                                    }
                                }
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                            }
                        }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if item.supportsSetLogging {
                            Text("\(item.prescribedSets ?? 0) sets · \(item.workingReps ?? item.prescribedReps ?? 0) reps")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ReconTheme.accentBright)
                            if let loadLabel {
                                Text(loadLabel).font(.footnote)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("\(item.recommendedRestSeconds)s rest")
                                .font(.caption)
                                .foregroundStyle(ReconMainChrome.primary.opacity(0.7))
                        } else {
                            Text(item.detail).font(.footnote)
                                .foregroundStyle(ReconMainChrome.primary.opacity(0.8))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
                    .frame(minHeight: 124)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(item.title), \(item.prescriptionSummary(unit: WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds)). Exercise details")
            .accessibilityIdentifier("exercise.details.\(number)")
            .contextMenu { if !isReadOnly { actions() } }
            .accessibilityHint(isReadOnly ? "Shows exercise instructions" : "Shows instructions. Touch and hold for logging and exercise options.")
            VStack(spacing: 0) {
              Button(action: toggleCompletion) {
                Image(systemName: isComplete ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(isComplete ? ReconTheme.accentBright : ReconMainChrome.secondary)
                    .frame(width: 44, height: 44)
                    .contentTransition(.symbolEffect(.replace))
            }
            .disabled(isReadOnly)
            .accessibilityLabel(isComplete ? "Mark \(item.title) incomplete" : "Complete \(item.title)")
            .accessibilityValue(isComplete ? "Checked" : "Unchecked")
            .accessibilityIdentifier("exercise.complete.\(number)")
              if let showSwap {
                Button(action: showSwap) {
                    VStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 16, weight: .semibold))
                        Text("Swap").font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(ReconTheme.accentBright)
                    .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Swap \(item.title)")
                .accessibilityIdentifier("exercise.swap.\(number)")
              }
            }
            .padding(.trailing, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .buttonStyle(.plain)
        .foregroundStyle(ReconMainChrome.primary)
        .background(ReconMainChrome.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 5)
        .animation(.easeOut(duration: 0.2), value: isComplete)
    }
}

struct WorkoutExerciseDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    var item: WorkoutItem
    var profile: ProfileSnapshot?

    var body: some View {
        WorkoutItemDetailView(item: item,
            exercise: item.supportsExerciseDemo ? ExerciseCatalogService.displayExercise(for: item, profile: profile) : nil,
            close: { dismiss() })
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
    }
}

private extension WorkoutItem {
    var supportsExerciseDemo: Bool {
        !["Cardio", "Activity", "Recovery"].contains(category)
    }
}

private struct WorkoutItemDetailView: View {
    @AppStorage("recon.weightUnit") private var weightUnitRaw = "us"
    @State private var imageIndex = 0
    var item: WorkoutItem
    var exercise: CatalogExercise?
    var close: () -> Void

    private var weightUnit: WorkoutWeightUnit { WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds }
    private var load: Double? { item.workingLoadPounds ?? item.startingLoadPounds }
    private var steps: [String] {
        (exercise?.instructions ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                media
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let exercise, !exercise.primaryMuscles.isEmpty {
                            Text(exercise.primaryMuscles.map { $0.capitalized }.joined(separator: " · "))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ReconTheme.accentBright)
                        }
                        Text(item.title)
                            .font(.title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if item.supportsSetLogging {
                        targets
                        if load != nil, item.loadBasis != .bodyweight, item.isEstimatedLoad != false {
                            Label("This weight is an estimate. Warm up first and lower it if needed.", systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(ReconMainChrome.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text(item.detail).font(.body)
                            .foregroundStyle(ReconMainChrome.secondary)
                    }
                    if !steps.isEmpty {
                        VStack(alignment: .leading, spacing: 20) {
                            Text("How to do it").font(.headline)
                            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .top, spacing: 14) {
                                    Text("\(index + 1)")
                                        .font(.footnote.bold().monospacedDigit())
                                        .foregroundStyle(ReconTheme.accentBright)
                                        .frame(width: 28, height: 28)
                                        .background(ReconTheme.accentBright.opacity(0.12), in: Circle())
                                        .accessibilityHidden(true)
                                    Text(step)
                                        .font(.subheadline)
                                        .lineSpacing(4)
                                        .foregroundStyle(ReconMainChrome.primary.opacity(0.85))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.top, 3)
                                }
                            }
                        }
                    }
                }
                .padding(22)
                .padding(.bottom, 20)
            }
        }
        .foregroundStyle(ReconMainChrome.primary)
        .background(ReconMainChrome.canvas.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.65), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close exercise details")
            .padding(14)
        }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                target(value: "\(item.prescribedSets ?? 0) × \(item.workingReps ?? item.prescribedReps ?? 0)", label: "SETS × REPS")
                if item.loadBasis == .bodyweight {
                    target(value: "Bodyweight", label: "LOAD")
                } else if let load {
                    target(value: "\(weightUnit.displayed(load).formatted(.number.precision(.fractionLength(0...1)))) \(weightUnit.symbol)",
                           label: item.loadBasis == .perHand ? "EACH HAND" : "TOTAL LOAD")
                }
            }
            Divider().overlay(ReconMainChrome.secondary.opacity(0.15))
            VStack(alignment: .leading, spacing: 10) {
                Label("\(item.recommendedRestSeconds)s rest between sets", systemImage: "timer")
                if let reserve = item.targetRepsInReserve {
                    Label("Finish with \(reserve) clean reps left", systemImage: "scope")
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(ReconMainChrome.primary.opacity(0.85))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .top) {
            Capsule().fill(ReconTheme.accentBright).frame(width: 42, height: 3)
        }
    }

    private func target(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value).font(.title2.bold()).minimumScaleFactor(0.8)
            Text(label).font(.caption2.weight(.semibold)).tracking(1)
                .foregroundStyle(ReconMainChrome.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var media: some View {
        ZStack(alignment: .bottom) {
            if let exercise, max(exercise.localImageNames.count, exercise.imageURLs.count) > 0 {
                let count = max(exercise.localImageNames.count, exercise.imageURLs.count)
                TabView(selection: $imageIndex) {
                    ForEach(0..<count, id: \.self) { index in
                        ExerciseImageView(
                            imageName: exercise.localImageNames.indices.contains(index) ? exercise.localImageNames[index] : nil,
                            fallbackURLs: exercise.imageURLs.indices.contains(index) ? [exercise.imageURLs[index]] : exercise.imageURLs,
                            contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white)
                        .tag(index)
                        .accessibilityLabel("\(item.title), demonstration image \(index + 1) of \(count)")
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                if count > 1 {
                    HStack(spacing: 6) {
                        ForEach(0..<count, id: \.self) { index in
                            Capsule().fill(index == imageIndex ? ReconTheme.accentBright : .white.opacity(0.5))
                                .frame(width: index == imageIndex ? 18 : 6, height: 6)
                        }
                    }
                    .padding(10)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(.bottom, 12)
                    .accessibilityHidden(true)
                }
            } else {
                Rectangle().fill(ReconTheme.accentBright.opacity(0.1))
                Image(systemName: CalendarActivityKind.kind(for: item).symbol)
                    .font(.system(size: 64))
                    .foregroundStyle(ReconTheme.accentBright)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 260)
        .clipped()
    }
}
