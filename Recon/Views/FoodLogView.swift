import PhotosUI
import SwiftData
import SwiftUI

struct FoodLogView: View {
    @Query(sort: \FoodEntry.date, order: .reverse) private var foodEntries: [FoodEntry]
    @State private var activeMode: FoodEntrySource?

    private var totals: DailyMacroTotals {
        NutritionCalculator.totals(for: foodEntries)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MetricCard(title: "Today logged", value: "\(totals.calories) kcal", footnote: "\(Int(totals.proteinGrams))P / \(Int(totals.carbsGrams))C / \(Int(totals.fatGrams))F")

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        addButton("Photo", "camera", .photo)
                        addButton("Barcode", "barcode.viewfinder", .barcode)
                        addButton("Text", "text.quote", .text)
                        addButton("Manual", "slider.horizontal.3", .manual)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Entries")
                            .font(.headline)

                        if foodEntries.isEmpty {
                            EmptyState(systemImage: "fork.knife.circle", title: "No food logged", message: "Add food by photo, barcode, text, or manual macros.")
                        } else {
                            ForEach(foodEntries) { entry in
                                FoodEntryRow(entry: entry)
                            }
                        }
                    }
                    .padding(16)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(16)
            }
            .navigationTitle("Food")
            .sheet(item: $activeMode) { mode in
                FoodEntrySheet(mode: mode)
            }
        }
    }

    private func addButton(_ title: String, _ systemImage: String, _ mode: FoodEntrySource) -> some View {
        Button {
            activeMode = mode
        } label: {
            VStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.title2)
                Text(title)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 96)
        }
        .buttonStyle(.bordered)
        .tint(.primary)
        .accessibilityLabel("Add food by \(title)")
    }
}

extension FoodEntrySource: Identifiable {
    var id: String { rawValue }
}

struct FoodEntryRow: View {
    @Environment(\.modelContext) private var modelContext
    var entry: FoodEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                Text("\(entry.calories) kcal  \(Int(entry.proteinGrams))P / \(Int(entry.carbsGrams))C / \(Int(entry.fatGrams))F")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                modelContext.delete(entry)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete \(entry.name)")
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var icon: String {
        switch entry.source {
        case .manual: "slider.horizontal.3"
        case .photo: "camera"
        case .barcode: "barcode"
        case .text: "text.quote"
        }
    }
}

struct FoodEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var mode: FoodEntrySource
    var estimator: FoodEstimationService = MockFoodEstimationService()

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var barcode = ""
    @State private var textInput = ""
    @State private var errorMessage: String?
    @State private var isEstimating = false
    @State private var draft = FoodDraft()

    var body: some View {
        NavigationStack {
            Form {
                inputSection
                confirmationSection
            }
            .navigationTitle(mode.label)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!draft.isValid)
                }
            }
        }
    }

    @ViewBuilder
    private var inputSection: some View {
        Section("Input") {
            switch mode {
            case .photo:
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label("Choose food photo", systemImage: "photo")
                }
                .onChange(of: selectedPhoto) { _, newValue in
                    Task { await estimatePhoto(newValue) }
                }
            case .barcode:
                TextField("Barcode number", text: $barcode)
                    .keyboardType(.numberPad)
                Button {
                    Task { await lookupBarcode() }
                } label: {
                    Label("Lookup barcode", systemImage: "barcode.viewfinder")
                }
            case .text:
                TextField("e.g. chicken rice bowl", text: $textInput, axis: .vertical)
                Button {
                    Task { await parseText() }
                } label: {
                    Label("Estimate from text", systemImage: "wand.and.stars")
                }
            case .manual:
                Text("Enter macros directly.")
                    .foregroundStyle(.secondary)
            }

            if isEstimating {
                SwiftUI.ProgressView("Estimating")
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var confirmationSection: some View {
        Section("Confirm macros") {
            TextField("Name", text: $draft.name)
            TextField("Calories", value: $draft.calories, format: .number)
                .keyboardType(.numberPad)
            TextField("Protein", value: $draft.protein, format: .number.precision(.fractionLength(1)))
                .keyboardType(.decimalPad)
            TextField("Carbs", value: $draft.carbs, format: .number.precision(.fractionLength(1)))
                .keyboardType(.decimalPad)
            TextField("Fat", value: $draft.fat, format: .number.precision(.fractionLength(1)))
                .keyboardType(.decimalPad)
            TextField("Notes", text: $draft.notes, axis: .vertical)
            if !draft.confidenceNote.isEmpty {
                Text(draft.confidenceNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func estimatePhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        await runEstimate {
            let data = try await item.loadTransferable(type: Data.self) ?? Data()
            return try await estimator.estimateFromPhoto(data)
        }
    }

    private func lookupBarcode() async {
        await runEstimate {
            try await estimator.lookupBarcode(barcode)
        }
    }

    private func parseText() async {
        await runEstimate {
            try await estimator.parseTextEntry(textInput)
        }
    }

    private func runEstimate(_ operation: @escaping () async throws -> FoodEstimate) async {
        isEstimating = true
        errorMessage = nil
        defer { isEstimating = false }

        do {
            draft.apply(try await operation())
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        modelContext.insert(
            FoodEntry(
                name: draft.name,
                source: mode,
                calories: draft.calories,
                proteinGrams: draft.protein,
                carbsGrams: draft.carbs,
                fatGrams: draft.fat,
                notes: draft.notes
            )
        )
        dismiss()
    }
}

struct FoodDraft {
    var name = ""
    var calories = 0
    var protein = 0.0
    var carbs = 0.0
    var fat = 0.0
    var notes = ""
    var confidenceNote = ""

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && calories > 0
    }

    mutating func apply(_ estimate: FoodEstimate) {
        name = estimate.name
        calories = estimate.calories
        protein = estimate.proteinGrams
        carbs = estimate.carbsGrams
        fat = estimate.fatGrams
        confidenceNote = estimate.confidenceNote
    }
}
