import SwiftData
import SwiftUI
import UIKit

struct WorkoutGuidedSessionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var sessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @Query private var completions: [WorkoutCompletion]
    @AppStorage("recon.weightUnit") private var weightUnitRaw = "us"
    var prescription: WorkoutPrescription
    var profile: ProfileSnapshot
    var storageScope: String
    var isReadOnly: Bool
    var showSwap: ((WorkoutItem) -> Void)? = nil
    @State private var rest: WorkoutRestCheckpoint?
    @State private var reps = 0
    @State private var loadPounds = 0.0
    @State private var repsInReserve: Int?
    @State private var selectedItem: WorkoutItem?
    @State private var saveError: String?
    @State private var showsSequence = true
    @FocusState private var fieldIsFocused: Bool

    private var weightUnit: WorkoutWeightUnit { WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds }
    private var checkpointKey: String {
        "recon.workoutRest.\(storageScope).\(prescription.id).\(Int(Calendar.current.startOfDay(for: prescription.date).timeIntervalSince1970))"
    }
    private var doneIDs: Set<String> {
        Set(completions.filter { $0.status == .done && DateHelpers.isSameDay($0.date, prescription.date) }.map(\.itemID))
    }
    private var nextItem: WorkoutItem? { prescription.items.first { !doneIDs.contains($0.id) } }
    private var sequence: [WorkoutSequenceStep] { WorkoutSessionSequence.steps(for: prescription.items) }
    private var currentSetIndex: Int? {
        guard let item = nextItem, item.supportsSetLogging else { return nil }
        let indices = loggedIndices(for: item)
        return (0..<(item.prescribedSets ?? 0)).first { !indices.contains($0) }
    }
    private var currentStepID: String {
        guard let item = nextItem else { return "complete" }
        return "\(item.id)-set-\(currentSetIndex ?? -1)"
    }
    private var restIsValid: Bool {
        guard let rest, nextItem != nil,
              let step = sequence.first(where: { $0.id == rest.afterStepID }),
              let item = prescription.items.first(where: { $0.id == step.itemID }),
              case let .set(index) = step.kind else { return false }
        return loggedIndices(for: item).contains(index)
    }
    private var canRecord: Bool {
        guard !isReadOnly, let item = nextItem else { return false }
        if !item.supportsSetLogging || currentSetIndex == nil { return true }
        return reps > 0 && loadPounds.isFinite && (item.loadBasis == .bodyweight ? loadPounds == 0 : loadPounds > 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let item = nextItem {
                if restIsValid {
                    restCard(next: item)
                } else {
                    exerciseCard(item)
                }
                DisclosureGroup("Session steps", isExpanded: $showsSequence) {
                    sessionSequence.padding(.top, 16)
                }
                .font(.subheadline.weight(.semibold))
                .tint(ReconTheme.accentBright)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(ReconTheme.accentBright)
                    Text("Workout complete")
                        .font(.title3.bold())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            }
        }
        .sheet(item: $selectedItem) { WorkoutExerciseDetailSheet(item: $0, profile: profile) }
        .alert("Couldn't save this set", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("Close", role: .cancel) { saveError = nil }
        } message: { Text(saveError ?? "") }
        .onAppear {
            if let data = UserDefaults.standard.data(forKey: checkpointKey) {
                rest = try? JSONDecoder().decode(WorkoutRestCheckpoint.self, from: data)
            }
            prepareFields()
            if !isReadOnly { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: currentStepID) { _, _ in
            prepareFields()
            if nextItem == nil { clearRest() }
        }
        .onChange(of: rest) { _, value in
            if let value, let data = try? JSONEncoder().encode(value) {
                UserDefaults.standard.set(data, forKey: checkpointKey)
            } else { UserDefaults.standard.removeObject(forKey: checkpointKey) }
        }
    }

    private func exerciseCard(_ item: WorkoutItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(currentSetIndex.map { "Set \($0 + 1) of \(item.prescribedSets ?? 1)" }
                      ?? (item.supportsSetLogging ? "Sets logged" : "Up next"),
                      systemImage: "play.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                Spacer()
                if let showSwap {
                    Button { showSwap(item) } label: {
                        Image(systemName: "arrow.triangle.2.circlepath").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Swap \(item.title)")
                }
                Button { selectedItem = item } label: {
                    Image(systemName: "info.circle").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("About \(item.title)")
            }
            Button { selectedItem = item } label: {
                VStack(alignment: .leading, spacing: 16) {
                    Text(item.title)
                        .font(.title3.bold())
                        .foregroundStyle(ReconMainChrome.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            if item.supportsSetLogging, currentSetIndex != nil {
                setFields(item)
                if let target = item.targetRepsInReserve {
                    Text("Aim to finish with \(target) clean reps left.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Picker("Reps left after this set", selection: $repsInReserve) {
                    Text("Reps left: not sure").tag(Int?.none)
                    ForEach(0...5, id: \.self) { value in
                        Text("\(value == 5 ? "5+" : String(value)) reps left").tag(Optional(value))
                    }
                }
                .pickerStyle(.menu)
                .tint(ReconMainChrome.primary)
                .font(.subheadline)
                .disabled(isReadOnly)
            } else {
                Text(item.supportsSetLogging ? "All your sets are saved. Tick off this exercise when you're ready." : item.detail)
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button(action: recordCurrentStep) {
                Label(item.supportsSetLogging && currentSetIndex != nil ? "Complete set" : "Complete exercise", systemImage: "checkmark")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(WorkoutPrimaryButtonStyle())
            .disabled(!canRecord)
            .opacity(canRecord ? 1 : 0.45)
            .accessibilityIdentifier("workout.completeSet")
        }
        .padding(20)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                .fill(ReconTheme.accentBright).frame(height: 4)
        }
    }

    private func setFields(_ item: WorkoutItem) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("REPS").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                TextField("Reps", value: $reps, format: .number)
                    .keyboardType(.numberPad)
                    .focused($fieldIsFocused)
                    .font(.title.bold())
                    .accessibilityLabel("Reps completed")
                    .accessibilityIdentifier("workout.reps")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Text(item.loadBasis == .bodyweight ? "LOAD" : item.loadBasis == .perHand ? "\(weightUnit.symbol.uppercased()) / HAND" : weightUnit.symbol.uppercased())
                    .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                if item.loadBasis == .bodyweight {
                    Text("Bodyweight").font(.headline).frame(minHeight: 42)
                } else {
                    TextField("Weight", value: Binding(
                        get: { weightUnit.displayed(loadPounds) },
                        set: { loadPounds = weightUnit.pounds(from: $0) }
                    ), format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .focused($fieldIsFocused)
                    .font(.title.bold())
                    .accessibilityLabel("Weight in \(weightUnit.symbol)")
                    .accessibilityIdentifier("workout.weight")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(ReconMainChrome.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .disabled(isReadOnly)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { fieldIsFocused = false }
            }
        }
    }

    private func restCard(next item: WorkoutItem) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let remaining = rest?.remaining(at: timeline.date) ?? 0
            VStack(spacing: 22) {
                Label(remaining == 0 ? "Rest complete" : "Rest", systemImage: "pause")
                    .font(.headline).foregroundStyle(ReconTheme.accentBright)
                Text(String(format: "%d:%02d", remaining / 60, remaining % 60))
                    .font(.system(size: 56, weight: .bold))
                    .monospacedDigit()
                    .accessibilityLabel("\(remaining) seconds of rest remaining")
                VStack(spacing: 6) {
                    Text("NEXT").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Text(item.title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    if let currentSetIndex {
                        Text("Set \(currentSetIndex + 1) · \(item.workingReps ?? item.prescribedReps ?? 0) reps")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 12) {
                    if remaining > 0 {
                        Button {
                            rest?.togglePause(at: .now)
                        } label: {
                            Label(rest?.pausedSeconds == nil ? "Pause" : "Resume", systemImage: rest?.pausedSeconds == nil ? "pause.fill" : "play.fill")
                                .font(.subheadline.weight(.bold)).frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.plain)
                        .background(ReconMainChrome.canvas, in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button(action: clearRest) {
                        Text(remaining > 0 ? "Skip rest" : "Let's go")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(WorkoutPrimaryButtonStyle())
                    .accessibilityIdentifier("workout.skipRest")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var sessionSequence: some View {
        VStack(spacing: 0) {
            ForEach(sequence) { step in
                if let item = prescription.items.first(where: { $0.id == step.itemID }) {
                    HStack(spacing: 14) {
                        Image(systemName: symbol(for: step, item: item))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(isComplete(step, item: item) ? ReconTheme.accentBright : .secondary)
                            .frame(width: 30, height: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            switch step.kind {
                            case let .rest(seconds):
                                Text("Rest · \(seconds) sec").font(.subheadline).foregroundStyle(.secondary)
                            case let .set(index):
                                Text(item.title).font(.subheadline.weight(.semibold))
                                Text("Set \(index + 1) · \(item.workingReps ?? item.prescribedReps ?? 0) reps")
                                    .font(.caption).foregroundStyle(.secondary)
                            case .activity:
                                Text(item.title).font(.subheadline.weight(.semibold))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .overlay(alignment: .bottomLeading) {
                        if step.id != sequence.last?.id { Rectangle().fill(ReconTheme.stroke).frame(width: 2, height: 8).offset(x: 14, y: 4) }
                    }
                }
            }
        }
    }

    private func loggedIndices(for item: WorkoutItem) -> Set<Int> {
        let sessionIDs = Set(sessions.filter {
            $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, prescription.date)
        }.map(\.id))
        let logIDs = Set(exerciseLogs.filter { sessionIDs.contains($0.sessionID) && $0.itemID == item.id }.map(\.id))
        return Set(setLogs.filter { logIDs.contains($0.exerciseLogID) }.map(\.setIndex))
    }

    private func isComplete(_ step: WorkoutSequenceStep, item: WorkoutItem) -> Bool {
        switch step.kind {
        case let .set(index): return doneIDs.contains(item.id) || loggedIndices(for: item).contains(index)
        case .activity: return doneIDs.contains(item.id)
        case .rest: return false
        }
    }

    private func symbol(for step: WorkoutSequenceStep, item: WorkoutItem) -> String {
        if isComplete(step, item: item) { return "checkmark.circle.fill" }
        if case .rest = step.kind { return "pause.circle" }
        return step.id == currentStepID ? "play.circle.fill" : "circle"
    }

    private func prepareFields() {
        guard let item = nextItem else { return }
        reps = item.workingReps ?? item.prescribedReps ?? 0
        let sessionIDs = Set(sessions.filter {
            $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, prescription.date)
        }.map(\.id))
        let logIDs = Set(exerciseLogs.filter { sessionIDs.contains($0.sessionID) && $0.itemID == item.id }.map(\.id))
        let previousLoad = setLogs.filter { logIDs.contains($0.exerciseLogID) }
            .max(by: { $0.setIndex < $1.setIndex })?.loadPounds
        loadPounds = item.loadBasis == .bodyweight ? 0 : previousLoad ?? item.workingLoadPounds ?? item.startingLoadPounds ?? 0
        repsInReserve = nil
    }

    private func clearRest() {
        rest = nil
        UserDefaults.standard.removeObject(forKey: checkpointKey)
    }

    private func recordCurrentStep() {
        guard canRecord, let item = nextItem else { return }
        let stepID = currentStepID
        do {
            let recorder = WorkoutSessionRecorder(context: modelContext)
            if let index = currentSetIndex, item.supportsSetLogging {
                try recorder.recordSet(item: item, index: index, reps: reps, loadPounds: loadPounds,
                    repsInReserve: repsInReserve, in: prescription)
                if let position = sequence.firstIndex(where: { $0.id == stepID }),
                   sequence.indices.contains(position + 1),
                   case let .rest(seconds) = sequence[position + 1].kind {
                    rest = WorkoutRestCheckpoint(afterStepID: stepID, endsAt: Date.now.addingTimeInterval(Double(seconds)))
                }
            } else {
                try recorder.setCompletion([item], complete: true, in: prescription)
            }
            fieldIsFocused = false
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } catch {
            saveError = "Your set hasn't been saved. Your entries are still here; tap Complete set to try again."
        }
    }
}
