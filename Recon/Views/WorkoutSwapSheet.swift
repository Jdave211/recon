import SwiftUI

struct WorkoutSwapSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("recon.weightUnit") private var weightUnitRaw = "us"
    @State private var equipment: WorkoutSwapEquipment = .gym
    @State private var selection: WorkoutItem?
    @State private var detailItem: WorkoutItem?
    @State private var error: String?
    @State private var options: [WorkoutSwapOption] = []
    var source: WorkoutItem
    var current: WorkoutItem
    var prescription: WorkoutPrescription
    var profile: ProfileSnapshot
    var unavailableReason: String?
    var prepare: (CatalogExercise) -> WorkoutItem
    var save: (WorkoutItem?) throws -> Void

    private struct OptionInputs: Equatable {
        var source: WorkoutItem
        var currentID: String
        var items: [WorkoutItem]
        var profile: ProfileSnapshot
        var equipment: WorkoutSwapEquipment
    }
    private var optionInputs: OptionInputs {
        OptionInputs(source: source, currentID: current.id, items: prescription.items, profile: profile, equipment: equipment)
    }
    private var unit: WorkoutWeightUnit { WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Replace \(current.title)").font(.title3.bold())
                        Text("For this day only. Saved on this device; your other sessions stay unchanged.")
                            .font(.subheadline).foregroundStyle(ReconMainChrome.secondary)
                    }
                    Picker("Equipment for this exercise", selection: $equipment) {
                        ForEach(WorkoutSwapEquipment.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(equipment == .bodyweight ? "No equipment needed." : equipment == .dumbbells ? "Dumbbells; some options also need a bench." : "Machines, cables and free weights.")
                        .font(.footnote).foregroundStyle(ReconMainChrome.secondary)

                    if let unavailableReason {
                        Label(unavailableReason, systemImage: "lock")
                            .font(.subheadline).foregroundStyle(ReconMainChrome.secondary)
                    } else if options.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No suitable \(equipment.title.lowercased()) swap").font(.headline)
                            Text("Nothing in the reviewed catalog preserves this movement and rep target without duplicating another exercise today. Try another equipment option.")
                                .font(.subheadline).foregroundStyle(ReconMainChrome.secondary)
                        }.padding(.vertical, 20)
                    } else {
                        ForEach(options) { option in optionRow(option) }
                    }
                    if current.id != source.id {
                        Button("Restore \(source.title)") { commit(nil) }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .disabled(unavailableReason != nil)
                    }
                }
                .padding(20)
                .padding(.bottom, 16)
            }
            .background(ReconMainChrome.canvas)
            .navigationTitle("Swap exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                if let selection, unavailableReason == nil {
                    Button("Use \(selection.title)") { commit(selection) }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 54)
                        .buttonStyle(WorkoutPrimaryButtonStyle())
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .background(ReconMainChrome.canvas)
                }
            }
            .sheet(item: $detailItem) { WorkoutExerciseDetailSheet(item: $0, profile: profile) }
            .alert("Couldn't swap this exercise", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("Close", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .onChange(of: equipment) { _, _ in selection = nil }
            .onChange(of: optionInputs, initial: true) { _, inputs in
                selection = nil
                options = WorkoutSubstitutionEngine.alternatives(for: inputs.source, in: inputs.items,
                    profile: inputs.profile, equipment: inputs.equipment).filter { $0.id != inputs.currentID }
            }
            .onAppear {
                if profile.equipment.contains(.fullGym) { equipment = .gym }
                else if profile.equipment.contains(.dumbbells) { equipment = .dumbbells }
                else { equipment = .bodyweight }
            }
        }
        .tint(ReconTheme.accentBright)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func optionRow(_ option: WorkoutSwapOption) -> some View {
        let item = prepare(option.exercise)
        return HStack(spacing: 10) {
            Button { selection = item } label: {
                HStack(spacing: 12) {
                    ExerciseImageView(exercise: option.exercise)
                        .frame(width: 70, height: 96).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(option.exercise.name).font(.subheadline.weight(.semibold))
                        Text(item.prescriptionSummary(unit: unit)).font(.footnote).foregroundStyle(ReconTheme.accentBright)
                        Text(option.reason).font(.caption).foregroundStyle(ReconMainChrome.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: selection?.id == item.id ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selection?.id == item.id ? ReconTheme.accentBright : ReconMainChrome.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select \(option.exercise.name). \(item.prescriptionSummary(unit: unit))")
            .accessibilityAddTraits(selection?.id == item.id ? .isSelected : [])
            Button { detailItem = item } label: {
                Image(systemName: "info.circle").frame(width: 44, height: 44)
            }.accessibilityLabel("About \(option.exercise.name)")
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func commit(_ replacement: WorkoutItem?) {
        do { try save(replacement); dismiss() }
        catch { self.error = "Your workout hasn't changed. The exercise may already have logged sets; close this sheet and try again." }
    }
}
