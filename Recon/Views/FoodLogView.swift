import PhotosUI
import SwiftData
import SwiftUI

private struct LegacyFoodLogView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var auth: AuthSessionStore
    @Query(sort: \FoodEntry.date, order: .reverse) private var foodEntries: [FoodEntry]
    @Query(sort: \NutritionDayLog.date, order: .reverse) private var nutritionDays: [NutritionDayLog]
    @Query(sort: \PlanRevision.effectiveDate, order: .reverse) private var revisions: [PlanRevision]
    @State private var activeMode: FoodEntrySource?
    @State private var showsNutritionHistory = false
    @State private var interactionFeedback = 0

    private var totals: DailyMacroTotals {
        NutritionCalculator.totals(for: foodEntries)
    }

    private var target: NutritionTarget {
        NutritionTarget(
            maintenanceCalories: NutritionCalculator.maintenanceCalories(for: profile.snapshot),
            macros: ProgressEngine.targetMacros(on: .now, profile: profile.snapshot, revisions: revisions)
        )
    }

    private var todayEntries: [FoodEntry] {
        foodEntries.filter { Calendar.current.isDateInToday($0.date) }
    }

    private var caloriesRemaining: Int {
        target.macros.calories - totals.calories
    }

    private var calorieProgress: Double {
        guard target.macros.calories > 0 else { return 0 }
        return min(Double(totals.calories) / Double(target.macros.calories), 1)
    }

    private var currentWeekInterval: DateInterval {
        Calendar.current.dateInterval(of: .weekOfYear, for: .now) ?? DateInterval(start: Calendar.current.startOfDay(for: .now), duration: 7 * 86_400)
    }

    private var weeklyCaloriesLogged: Int {
        foodEntries.filter { currentWeekInterval.contains($0.date) }.reduce(0) { $0 + $1.calories }
    }

    private var weeklyCalorieBudget: Int {
        (0..<7).reduce(0) { total, offset in
            guard let day = Calendar.current.date(byAdding: .day, value: offset, to: currentWeekInterval.start) else { return total }
            return total + ProgressEngine.targetMacros(on: day, profile: profile.snapshot, revisions: revisions).calories
        }
    }

    private var todayLog: NutritionDayLog? {
        nutritionDays.first { Calendar.current.isDateInToday($0.date) }
    }

    private var isDayFinished: Bool {
        todayLog?.status == .finished
    }

    private var nutritionAdherenceDays: [NutritionAdherenceDay] {
        let calendar = Calendar.current
        let entriesByDay = Dictionary(grouping: foodEntries) {
            calendar.startOfDay(for: $0.date)
        }
        let finishedDays = Set(nutritionDays.compactMap { log in
            log.status == .finished ? calendar.startOfDay(for: log.date) : nil
        })
        var days = Dictionary(uniqueKeysWithValues: finishedDays.map { day in
            let calories = entriesByDay[day, default: []].reduce(0) { $0 + $1.calories }
            let target = ProgressEngine.targetMacros(
                on: day,
                profile: profile.snapshot,
                revisions: revisions
            ).calories
            let record = NutritionAdherenceDay(date: day, calories: calories, target: target)
            return (day, record)
        })

#if DEBUG
        for sample in sampleNutritionAdherenceDays(calendar: calendar) where days[sample.date] == nil {
            days[sample.date] = sample
        }
#endif
        return days.values.sorted { $0.date > $1.date }
    }

    private func sampleNutritionAdherenceDays(calendar: Calendar) -> [NutritionAdherenceDay] {
        let today = calendar.startOfDay(for: .now)
        let samples: [(daysAgo: Int, ratio: Double)] = [
            (1, 0.97), (2, 1.08), (4, 0.84), (6, 1.13), (8, 0.94), (11, 1.19),
            (14, 1.04), (18, 0.76), (21, 0.91), (25, 1.16), (29, 0.98), (34, 0.81),
            (39, 1.07), (45, 0.72), (51, 0.95), (58, 1.14), (64, 1.02), (72, 0.87),
            (79, 1.09), (87, 0.79), (96, 0.96), (106, 1.18), (117, 1.05), (129, 0.89)
        ]

        return samples.compactMap { sample in
            guard let date = calendar.date(byAdding: .day, value: -sample.daysAgo, to: today) else { return nil }
            let target = ProgressEngine.targetMacros(
                on: date,
                profile: profile.snapshot,
                revisions: revisions
            ).calories
            return NutritionAdherenceDay(
                date: calendar.startOfDay(for: date),
                calories: Int((Double(target) * sample.ratio).rounded()),
                target: target
            )
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    pageHeader
                    nutritionSummary
                    Button {
                        interactionFeedback += 1
                        showsNutritionHistory = true
                    } label: {
                        NutritionAdherenceCard(display: NutritionGridDisplay(days: nutritionAdherenceDays))
                    }
                    .buttonStyle(FoodHistoryCardButtonStyle())
                    .accessibilityHint("Opens nutrition history")
                    loggingControls
                    entriesSection
                }
                .padding(16)
            }
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .scrollIndicators(.hidden)
            .safeAreaPadding(.bottom, 88)
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.impact(weight: .light), trigger: interactionFeedback)
            .sheet(item: $activeMode) { mode in
                FoodEntrySheet(mode: mode, estimator: FoodDataServiceFactory.make(client: auth.client))
            }
            .sheet(isPresented: $showsNutritionHistory) {
                NutritionAdherenceDetailSheet(days: nutritionAdherenceDays)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("TODAY")
                    .font(.caption.weight(.black))
                    .foregroundStyle(ReconTheme.accentBright)
                Text("Food")
                    .font(ReconTypography.pageTitle)
                    .foregroundStyle(ReconMainChrome.primary)
            }
            Spacer()
            Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
    }

    private var nutritionSummary: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(caloriesRemaining >= 0 ? "CALORIES LEFT" : "CALORIES OVER")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.secondary)
                    Text("\(abs(caloriesRemaining))")
                        .font(.system(size: 44, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(ReconMainChrome.primary)
                        .contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(totals.calories.formatted())")
                        .font(.headline.monospacedDigit().weight(.bold))
                    Text("of \(target.macros.calories.formatted())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            ReconProgressMeter(progress: calorieProgress, tint: caloriesRemaining >= 0 ? ReconTheme.accentBright : .orange)

            VStack(spacing: 10) {
                MacroMiniProgress(title: "Protein", current: Int(totals.proteinGrams.rounded()), target: target.macros.proteinGrams)
                HStack {
                    Text("Carbs \(Int(totals.carbsGrams.rounded())) / \(target.macros.carbsGrams)g")
                    Spacer()
                    Text("Fat \(Int(totals.fatGrams.rounded())) / \(target.macros.fatGrams)g")
                }
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
            }

            HStack {
                Label("This week", systemImage: "calendar")
                Spacer()
                Text("\(weeklyCaloriesLogged.formatted()) / \(weeklyCalorieBudget.formatted()) cal")
                    .monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            Divider()

            Button {
                toggleFinishedDay()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isDayFinished ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isDayFinished ? ReconTheme.accentBright : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isDayFinished ? "Day finished" : "Finish day")
                            .font(.subheadline.weight(.bold))
                        Text(isDayFinished ? "Included in your weekly review" : "Tell Recon this log is complete")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isDayFinished {
                        Text("UNDO")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(todayEntries.isEmpty && !isDayFinished)
            .opacity(todayEntries.isEmpty && !isDayFinished ? 0.45 : 1)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var loggingControls: some View {
        VStack(spacing: 12) {
            Button {
                open(.manual)
            } label: {
                HStack {
                    Image(systemName: "plus")
                        .font(.body.weight(.bold))
                    Text("Log food")
                        .font(.headline.weight(.bold))
                }
                .foregroundStyle(ReconMainChrome.canvas)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(ReconMainChrome.primary, in: Capsule())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                captureButton("Photo", "camera.fill", .photo)
                captureButton("Scan", "barcode.viewfinder", .barcode)
                captureButton("Describe", "text.quote", .text)
            }
        }
    }

    private var entriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Today")
                    .font(.headline)
                Spacer()
                Text("\(todayEntries.count) entries")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if todayEntries.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(.secondary)
                    Text("Nothing logged yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            } else {
                ForEach(Array(todayEntries.enumerated()), id: \.element.id) { index, entry in
                    FoodEntryRow(entry: entry)
                    if index < todayEntries.count - 1 {
                        Divider()
                    }
                }
            }
        }
    }

    private func captureButton(_ title: String, _ systemImage: String, _ mode: FoodEntrySource) -> some View {
        Button {
            open(mode)
        } label: {
            VStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.headline)
                    .frame(width: 42, height: 42)
                    .background(ReconMainChrome.card, in: Circle())
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(ReconMainChrome.primary)
            .frame(maxWidth: .infinity, minHeight: 66)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add food by \(title)")
    }

    private func open(_ mode: FoodEntrySource) {
        activeMode = mode
        interactionFeedback += 1
    }

    private func toggleFinishedDay() {
        interactionFeedback += 1
        if let todayLog {
            todayLog.setFinished(!isDayFinished)
        } else {
            modelContext.insert(NutritionDayLog(status: .finished, finishedAt: .now))
        }
    }
}

struct NutritionAdherenceDay: Identifiable {
    let date: Date
    let calories: Int
    let target: Int

    var id: Date { date }

    var deviation: Double {
        guard target > 0 else { return 1 }
        return abs(Double(calories - target)) / Double(target)
    }

    var accuracy: Double {
        max(1 - deviation, 0)
    }

    var level: Int {
        switch deviation {
        case ...0.10: 4
        case ...0.15: 3
        case ...0.20: 2
        default: 1
        }
    }
}

private struct FoodHistoryCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .offset(y: configuration.isPressed ? 2 : 0)
            .shadow(
                color: .black.opacity(configuration.isPressed ? 0.025 : 0.06),
                radius: configuration.isPressed ? 3 : 8,
                y: configuration.isPressed ? 1 : 3
            )
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct NutritionAdherenceCard: View {
    let display: NutritionGridDisplay
    private let weekCount = 20
    private let cellSpacing: CGFloat = 3
    private let accent = ReconMainChrome.success

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nutrition consistency")
                        .font(.system(size: 14, weight: .bold))
                    Text("Your last 20 weeks")
                        .font(.system(size: 10))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
                Spacer()
                HStack(spacing: 7) {
                    Label("\(display.averageAccuracy)% avg", systemImage: "fork.knife")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(accent)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
            }

            monthLabels
            contributionGrid

            HStack(spacing: 0) {
                metric(value: "\(display.trackedDays)", label: "TRACKED DAYS")
                Divider().frame(height: 30).overlay(ReconMainChrome.border)
                metric(value: "\(display.goalDays)", label: "GOAL DAYS")
                Divider().frame(height: 30).overlay(ReconMainChrome.border)
                accuracyLegend
            }
        }
        .foregroundStyle(ReconMainChrome.primary)
        .padding(14)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(ReconMainChrome.border.opacity(0.72), lineWidth: 1)
        }
    }

    private var monthLabels: some View {
        HStack {
            Text(display.monthLabels[0])
            Spacer()
            Text(display.monthLabels[1])
            Spacer()
            Text(display.monthLabels[2])
        }
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(ReconMainChrome.secondary)
        .padding(.leading, 17)
    }

    private var contributionGrid: some View {
        GeometryReader { proxy in
            let labelsWidth: CGFloat = 14
            let labelsToGridSpacing: CGFloat = 5
            let available = max(
                proxy.size.width
                    - labelsWidth
                    - labelsToGridSpacing
                    - (CGFloat(weekCount - 1) * cellSpacing),
                0
            )
            let cell = floor(available / CGFloat(weekCount))
            HStack(alignment: .top, spacing: labelsToGridSpacing) {
                VStack(alignment: .leading, spacing: cellSpacing) {
                    ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, day in
                        Text(day)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(ReconMainChrome.secondary)
                            .frame(height: cell)
                    }
                }
                .frame(width: labelsWidth, alignment: .leading)

                Canvas { context, _ in
                    for week in 0..<weekCount {
                        for day in 0..<7 {
                            let index = week * 7 + day
                            let origin = CGPoint(
                                x: CGFloat(week) * (cell + cellSpacing),
                                y: CGFloat(day) * (cell + cellSpacing)
                            )
                            let rect = CGRect(origin: origin, size: CGSize(width: cell, height: cell))
                            let path = Path(roundedRect: rect, cornerRadius: 2.5)
                            context.fill(path, with: .color(fillColor(level: display.levels[index])))
                            if index == display.todayIndex {
                                context.stroke(
                                    path,
                                    with: .color(ReconMainChrome.primary.opacity(0.8)),
                                    lineWidth: 1
                                )
                            }
                        }
                    }
                }
                .frame(
                    width: CGFloat(weekCount) * cell + CGFloat(weekCount - 1) * cellSpacing,
                    height: 7 * cell + 6 * cellSpacing
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 116)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nutrition consistency, \(display.trackedDays) tracked days and \(display.goalDays) goal days")
    }

    private func fillColor(level: Int) -> Color {
        switch level {
        case 1: accent.opacity(0.28)
        case 2: accent.opacity(0.48)
        case 3: accent.opacity(0.70)
        case 4...: accent
        default: ReconMainChrome.border.opacity(0.52)
        }
    }

    private func metric(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .bold).monospacedDigit())
            Text(label)
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(ReconMainChrome.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var accuracyLegend: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach(1...4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(fillColor(level: level))
                        .frame(width: 9, height: 9)
                }
            }
            Text("ACCURACY")
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(ReconMainChrome.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct NutritionAdherenceDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let days: [NutritionAdherenceDay]

    private let accent = ReconMainChrome.success

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "fork.knife")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(accent)
                            .frame(width: 34, height: 34)
                            .background(ReconMainChrome.canvas.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Tracked days")
                                .font(.system(size: 15, weight: .bold))
                            Text("Deeper orange means your logged calories landed closer to that day’s plan target.")
                                .font(.system(size: 12))
                                .foregroundStyle(ReconMainChrome.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16))

                    Text("Recent days")
                        .font(.system(size: 17, weight: .bold))

                    if days.isEmpty {
                        ContentUnavailableView("No finished days yet", systemImage: "fork.knife")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(days.prefix(30).enumerated()), id: \.element.id) { index, day in
                                NutritionAdherenceRow(day: day, accent: accent)
                                if index < min(days.count, 30) - 1 {
                                    Divider()
                                        .overlay(ReconMainChrome.border.opacity(0.7))
                                        .padding(.leading, 52)
                                }
                            }
                        }
                        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .foregroundStyle(ReconMainChrome.primary)
                .padding(16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .navigationTitle("Nutrition history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }
        }
    }
}

private struct NutritionAdherenceRow: View {
    let day: NutritionAdherenceDay
    let accent: Color

    private var status: String {
        let difference = day.calories - day.target
        if abs(difference) < 10 { return "On target" }
        return "\(abs(difference).formatted()) cal \(difference > 0 ? "over" : "under")"
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(day.date, format: .dateTime.month(.abbreviated))
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .textCase(.uppercase)
                Text(day.date, format: .dateTime.day())
                    .font(.system(size: 17, weight: .bold).monospacedDigit())
            }
            .frame(width: 40)

            RoundedRectangle(cornerRadius: 2.5)
                .fill(accent.opacity([0.28, 0.48, 0.70, 1][max(min(day.level, 4), 1) - 1]))
                .frame(width: 10, height: 42)

            VStack(alignment: .leading, spacing: 4) {
                Text("\(day.calories.formatted()) / \(day.target.formatted()) cal")
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(ReconMainChrome.secondary)
            }
            Spacer()
            Text("\(Int((day.accuracy * 100).rounded()))%")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 12)
        .frame(height: 68)
    }
}

private struct ReconProgressMeter: View {
    var progress: Double
    var tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.45))
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 10)
    }
}

private struct MacroMiniProgress: View {
    var title: String
    var current: Int
    var target: Int

    private var progress: Double {
        guard target > 0 else { return 0 }
        return min(Double(current) / Double(target), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text("\(current)/\(target)g")
                .font(.caption.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            ReconProgressMeter(progress: progress, tint: ReconTheme.warmWhite)
                .frame(height: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .contentShape(Rectangle())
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
    var estimator: any FoodDataService

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var barcode = ""
    @State private var textInput = ""
    @State private var errorMessage: String?
    @State private var isEstimating = false
    @State private var draft = FoodDraft()
    @State private var searchResults: [FoodEstimate] = []
    @State private var requiresConfirmation = false
    @State private var confirmedEstimate = false

    var body: some View {
        NavigationStack {
            Form {
                inputSection
                confirmationSection
            }
            .scrollContentBackground(.hidden)
            .reconScreenBackground()
            .navigationTitle(mode.label)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!draft.isValid || (requiresConfirmation && !confirmedEstimate))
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
                TextField("Search foods or enter your own", text: $textInput)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { Task { await searchFoods() } }
                Button {
                    Task { await searchFoods() }
                } label: {
                    Label("Search food database", systemImage: "magnifyingglass")
                }

                ForEach(searchResults, id: \.providerID) { result in
                    Button {
                        selectEstimate(result)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.name)
                                .foregroundStyle(.primary)
                            Text("\(result.servingDescription) · \(result.calories) cal · \(Int(result.proteinGrams.rounded()))g protein")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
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
            TextField("Serving", text: $draft.servingDescription)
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
            if requiresConfirmation {
                Toggle("I checked the serving and macros", isOn: $confirmedEstimate)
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

    private func searchFoods() async {
        isEstimating = true
        errorMessage = nil
        defer { isEstimating = false }
        do {
            searchResults = try await estimator.searchFoods(textInput)
        } catch {
            searchResults = []
            errorMessage = error.localizedDescription
        }
    }

    private func runEstimate(_ operation: @escaping () async throws -> FoodEstimate) async {
        isEstimating = true
        errorMessage = nil
        defer { isEstimating = false }

        do {
            selectEstimate(try await operation())
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func selectEstimate(_ estimate: FoodEstimate) {
        draft.apply(estimate)
        requiresConfirmation = true
        confirmedEstimate = false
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
                notes: draft.notes,
                servingDescription: draft.servingDescription,
                providerID: draft.providerID,
                providerName: draft.providerName,
                wasConfirmed: !requiresConfirmation || confirmedEstimate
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
    var servingDescription = ""
    var providerID: String?
    var providerName: String?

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
        servingDescription = estimate.servingDescription
        providerID = estimate.providerID
        providerName = estimate.providerName
    }
}

// MARK: - Lightweight food dashboard

struct FoodLogView: View {
    @Bindable var profile: UserProfile
    @EnvironmentObject private var auth: AuthSessionStore
    @Query private var foodEntries: [FoodEntry]
    @Query(sort: \PlanRevision.effectiveDate, order: .reverse) private var revisions: [PlanRevision]

    @State private var selectedDate = Calendar.current.startOfDay(for: .now)
    @State private var activeMode: FoodEntrySource?
    @State private var showsLogOptions = false
    @State private var showsNutritionHistory = false
    @State private var showsMealHistory = false
    @State private var adherenceDays: [NutritionAdherenceDay] = []
    @State private var nutritionRail = NutritionRailDisplay.empty
    @State private var interactionFeedback = 0

    init(profile: UserProfile) {
        self.profile = profile
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let historyStart = calendar.date(byAdding: .day, value: -56, to: today) ?? today
        _foodEntries = Query(
            filter: #Predicate<FoodEntry> { entry in
                entry.date >= historyStart
            },
            sort: \FoodEntry.date,
            order: .reverse
        )
    }

    private var daySummary: FoodDaySummary {
        let calendar = Calendar.current
        let date = selectedDate
        let entries = foodEntries.filter { calendar.isDate($0.date, inSameDayAs: date) }
        let totals = if entries.isEmpty && calendar.isDateInToday(date) {
            SampleFoodUpload.exampleTotals
        } else {
            entries.reduce(.zero) { total, entry in
                DailyMacroTotals(
                    calories: total.calories + entry.calories,
                    proteinGrams: total.proteinGrams + entry.proteinGrams,
                    carbsGrams: total.carbsGrams + entry.carbsGrams,
                    fatGrams: total.fatGrams + entry.fatGrams
                )
            }
        }
        return FoodDaySummary(
            date: date,
            entries: entries,
            totals: totals,
            target: ProgressEngine.targetMacros(on: date, profile: profile.snapshot, revisions: revisions)
        )
    }

    private var weekDates: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let mondayOffset = -((weekday + 5) % 7)
        let monday = calendar.date(byAdding: .day, value: mondayOffset, to: today) ?? today
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var historyFingerprint: Int {
        var hasher = Hasher()
        for entry in foodEntries {
            hasher.combine(entry.id)
            hasher.combine(entry.date)
            hasher.combine(entry.calories)
        }
        for revision in revisions {
            hasher.combine(revision.id)
            hasher.combine(revision.effectiveDate)
        }
        return hasher.finalize()
    }

    var body: some View {
        let summary = daySummary

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    pageHeader
                    weekPicker
                    nutritionSummary(summary)
                        .padding(.vertical, 12)
                    recentEntriesSection(summary)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 86)
            }
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .scrollIndicators(.hidden)
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.impact(weight: .light), trigger: interactionFeedback)
            .confirmationDialog("Log food", isPresented: $showsLogOptions, titleVisibility: .visible) {
                Button("Search or enter food") { open(.manual) }
                Button("Take or choose photo") { open(.photo) }
                Button("Scan barcode") { open(.barcode) }
                Button("Describe a meal") { open(.text) }
            }
            .sheet(item: $activeMode) { mode in
                FoodEntrySheet(mode: mode, estimator: FoodDataServiceFactory.make(client: auth.client))
            }
            .sheet(isPresented: $showsNutritionHistory) {
                NutritionAdherenceDetailSheet(days: adherenceDays)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .fullScreenCover(isPresented: $showsMealHistory) {
                FoodUploadHistorySheet()
                    .preferredColorScheme(.dark)
            }
            .task(id: historyFingerprint) {
                rebuildNutritionRail()
            }
        }
    }

    private var pageHeader: some View {
        HStack(spacing: 7) {
            Image(systemName: "apple.logo")
                .font(.system(size: 17, weight: .bold))
            Text("Recon")
                .font(.system(size: 18, weight: .bold, design: .rounded))
            Spacer()
            Button {
                showsLogOptions = true
                interactionFeedback += 1
            } label: {
                Text("+ Add food")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReconMainChrome.canvas)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(ReconMainChrome.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens food logging options")
        }
        .foregroundStyle(ReconMainChrome.primary)
        .frame(height: 38)
    }

    private var weekPicker: some View {
        HStack(spacing: 0) {
            ForEach(weekDates, id: \.self) { date in
                Button {
                    selectedDate = date
                    interactionFeedback += 1
                } label: {
                    VStack(spacing: 6) {
                        Text(date, format: .dateTime.weekday(.narrow))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(ReconMainChrome.secondary)

                        Text(date, format: .dateTime.day())
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(
                                Calendar.current.isDate(date, inSameDayAs: selectedDate)
                                    ? ReconMainChrome.canvas
                                    : ReconMainChrome.primary
                            )
                            .frame(width: 30, height: 30)
                            .background {
                                Circle()
                                    .fill(
                                        Calendar.current.isDate(date, inSameDayAs: selectedDate)
                                            ? ReconMainChrome.primary
                                            : ReconMainChrome.card
                                    )
                            }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func nutritionSummary(_ summary: FoodDaySummary) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    (
                        Text("\(summary.totals.calories)")
                            .font(.system(size: 42, weight: .medium, design: .default))
                        + Text("/\(summary.target.calories)")
                            .font(.system(size: 24, weight: .regular, design: .default))
                    )
                    .foregroundStyle(ReconMainChrome.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .contentTransition(.numericText())
                    Text("Calories eaten")
                        .font(.system(size: 13, weight: .regular, design: .default))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                FoodCalorieRing(
                    progress: summary.calorieProgress,
                    consumed: summary.totals.calories,
                    target: summary.target.calories
                )
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 116)
            .background(
                ReconMainChrome.card,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(ReconMainChrome.border.opacity(0.72), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.24), radius: 12, y: 6)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(minimum: 0), spacing: 8),
                    count: 3
                ),
                spacing: 8
            ) {
                FoodMacroRing(
                    title: "Protein",
                    current: Int(summary.totals.proteinGrams.rounded()),
                    target: summary.target.proteinGrams,
                    tint: Color(red: 0.98, green: 0.34, blue: 0.39),
                    kind: .protein
                )
                FoodMacroRing(
                    title: "Carbs",
                    current: Int(summary.totals.carbsGrams.rounded()),
                    target: summary.target.carbsGrams,
                    tint: Color(red: 0.26, green: 0.52, blue: 0.95),
                    kind: .carbs
                )
                FoodMacroRing(
                    title: "Fats",
                    current: Int(summary.totals.fatGrams.rounded()),
                    target: summary.target.fatGrams,
                    tint: Color(red: 0.98, green: 0.57, blue: 0.22),
                    kind: .fats
                )
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func recentEntriesSection(_ summary: FoodDaySummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    showsMealHistory = true
                    interactionFeedback += 1
                } label: {
                    HStack(spacing: 7) {
                        Text("Recently uploaded")
                            .font(.system(size: 16, weight: .bold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(ReconMainChrome.card, in: Circle())
                    }
                    .frame(minHeight: 44)
                    .foregroundStyle(ReconMainChrome.primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open meal history")
                .accessibilityHint("Shows all uploaded meals grouped by date")
                Spacer()
                Text(summary.date, format: .dateTime.month(.abbreviated).day())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ReconMainChrome.secondary)
            }

            HStack(alignment: .top, spacing: 10) {
                Group {
                    if summary.entries.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(SampleFoodUpload.examples.prefix(2).enumerated()), id: \.element.id) { index, sample in
                                SampleFoodEntryRow(sample: sample)
                                if index < min(SampleFoodUpload.examples.count, 2) - 1 {
                                    Divider()
                                        .overlay(ReconMainChrome.border.opacity(0.55))
                                        .padding(.leading, 90)
                                }
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(summary.entries.prefix(2).enumerated()), id: \.element.id) { index, entry in
                                FastFoodEntryRow(entry: entry)
                                if index < min(summary.entries.count, 2) - 1 {
                                    Divider()
                                        .overlay(ReconMainChrome.border.opacity(0.55))
                                        .padding(.leading, 70)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)

                Button {
                    showsNutritionHistory = true
                    interactionFeedback += 1
                } label: {
                    VerticalNutritionConsistencyRail(display: nutritionRail)
                }
                .buttonStyle(FoodHistoryCardButtonStyle())
                .accessibilityHint("Opens nutrition history")
            }
        }
    }

    private func open(_ mode: FoodEntrySource) {
        activeMode = mode
        interactionFeedback += 1
    }

    private func rebuildNutritionRail() {
        let calendar = Calendar.current
        let entriesByDay = Dictionary(grouping: foodEntries) {
            calendar.startOfDay(for: $0.date)
        }
        let days = entriesByDay.map { day, entries in
            NutritionAdherenceDay(
                date: day,
                calories: entries.reduce(0) { $0 + $1.calories },
                target: ProgressEngine.targetMacros(
                    on: day,
                    profile: profile.snapshot,
                    revisions: revisions
                ).calories
            )
        }
        let sortedDays = days.sorted { $0.date > $1.date }
        adherenceDays = sortedDays
        let hasTodayEntry = entriesByDay.keys.contains { calendar.isDateInToday($0) }
        nutritionRail = NutritionRailDisplay(days: sortedDays, previewToday: !hasTodayEntry)
    }

}

private struct FoodUploadHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FoodEntry.date, order: .reverse) private var entries: [FoodEntry]

    private var sections: [FoodUploadDaySection] {
        let calendar = Calendar.current
        return Dictionary(grouping: entries) { entry in
            calendar.startOfDay(for: entry.date)
        }
        .map { date, entries in
            FoodUploadDaySection(
                date: date,
                entries: entries.sorted { $0.date > $1.date }
            )
        }
        .sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if sections.isEmpty {
                        sampleSection
                    } else {
                        ForEach(sections) { section in
                            mealSection(section)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .navigationTitle("Meal history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ReconMainChrome.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }
        }
    }

    @ViewBuilder
    private func mealSection(_ section: FoodUploadDaySection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                date: section.date,
                count: section.entries.count,
                calories: section.totalCalories
            )

            VStack(spacing: 0) {
                ForEach(Array(section.entries.enumerated()), id: \.element.id) { index, entry in
                    FastFoodEntryRow(entry: entry)
                    if index < section.entries.count - 1 {
                        Divider()
                            .overlay(ReconMainChrome.border.opacity(0.55))
                            .padding(.leading, 90)
                    }
                }
            }
        }
    }

    private var sampleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                date: .now,
                count: SampleFoodUpload.examples.count,
                calories: SampleFoodUpload.exampleTotals.calories
            )

            VStack(spacing: 0) {
                ForEach(Array(SampleFoodUpload.examples.enumerated()), id: \.element.id) { index, sample in
                    SampleFoodEntryRow(sample: sample)
                    if index < SampleFoodUpload.examples.count - 1 {
                        Divider()
                            .overlay(ReconMainChrome.border.opacity(0.55))
                            .padding(.leading, 90)
                    }
                }
            }
        }
    }

    private func sectionHeader(date: Date, count: Int, calories: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(dateLabel(for: date))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(ReconMainChrome.primary)
            Spacer()
            Text("\(count) \(count == 1 ? "meal" : "meals") · \(calories.formatted()) cal")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(ReconMainChrome.secondary)
        }
    }

    private func dateLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }
}

private struct FoodUploadDaySection: Identifiable {
    let date: Date
    let entries: [FoodEntry]

    var id: Date { date }
    var totalCalories: Int { entries.reduce(0) { $0 + $1.calories } }
}

private struct FoodDaySummary {
    let date: Date
    let entries: [FoodEntry]
    let totals: DailyMacroTotals
    let target: MacroTarget

    var caloriesRemaining: Int {
        target.calories - totals.calories
    }

    var calorieProgress: Double {
        guard target.calories > 0 else { return 0 }
        return min(Double(totals.calories) / Double(target.calories), 1)
    }
}

private struct FoodCalorieRing: View {
    let progress: Double
    let consumed: Int
    let target: Int

    var body: some View {
        ZStack {
            Circle()
                .stroke(ReconMainChrome.subdued.opacity(0.52), lineWidth: 6)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(ReconMainChrome.primary, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "flame.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(ReconMainChrome.primary)
        }
        .foregroundStyle(ReconMainChrome.primary)
        .frame(width: 82, height: 82)
        .accessibilityLabel("\(consumed) of \(target) calories")
    }
}

private enum MacroNutrientKind {
    case protein
    case carbs
    case fats

    var assetName: String {
        switch self {
        case .protein: "MacroProtein"
        case .carbs: "MacroCarbs"
        case .fats: "MacroFats"
        }
    }
}

private struct FoodMacroRing: View {
    let title: String
    let current: Int
    let target: Int
    let tint: Color
    let kind: MacroNutrientKind

    private var progress: Double {
        guard target > 0 else { return 0 }
        return min(Double(current) / Double(target), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 1) {
                (
                    Text("\(current)")
                        .font(.system(size: 15, weight: .semibold, design: .default))
                    + Text("/\(target)g")
                        .font(.system(size: 12, weight: .regular, design: .default))
                        .foregroundStyle(ReconMainChrome.primary.opacity(0.82))
                )
                .foregroundStyle(ReconMainChrome.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                Text("\(title) eaten")
                    .font(.system(size: 9, weight: .regular, design: .default))
                    .foregroundStyle(ReconMainChrome.secondary)
            }

            ZStack {
                Circle()
                    .stroke(ReconMainChrome.subdued.opacity(0.42), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                MacroNutrientIcon(kind: kind, tint: tint)
            }
            .frame(width: 66, height: 66)
            .frame(maxWidth: .infinity)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(ReconMainChrome.border.opacity(0.62), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.10), radius: 5, y: 3)
        .accessibilityLabel("\(title), \(current) of \(target) grams")
    }
}

private struct MacroNutrientIcon: View {
    let kind: MacroNutrientKind
    let tint: Color

    var body: some View {
        Image(kind.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(tint)
            .frame(width: 25, height: 25)
        .accessibilityHidden(true)
    }
}

private struct FastFoodEntryRow: View {
    @Environment(\.modelContext) private var modelContext
    let entry: FoodEntry

    var body: some View {
        HStack(spacing: 12) {
            FoodEntryThumbnail(source: entry.source, tint: thumbnailColor)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.name)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ReconMainChrome.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(entry.date, format: .dateTime.hour().minute())
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(ReconMainChrome.secondary)
                }

                FoodUploadMetrics(
                    calories: entry.calories,
                    protein: Int(entry.proteinGrams.rounded()),
                    carbs: Int(entry.carbsGrams.rounded()),
                    fats: Int(entry.fatGrams.rounded())
                )
            }
        }
        .padding(8)
        .frame(minHeight: 94)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) {
                modelContext.delete(entry)
            }
        }
    }

    private var thumbnailColor: Color {
        switch entry.source {
        case .manual: ReconMainChrome.success
        case .photo: ReconMainChrome.info
        case .barcode: .orange
        case .text: .purple
        }
    }
}

private struct SampleFoodUpload: Identifiable {
    let id: String
    let name: String
    let time: String
    let imageName: String
    let calories: Int
    let protein: Int
    let carbs: Int
    let fats: Int

    static let examples = [
        SampleFoodUpload(
            id: "salmon",
            name: "Grilled Salmon",
            time: "12:37 PM",
            imageName: "FoodSalmon",
            calories: 550,
            protein: 35,
            carbs: 40,
            fats: 28
        ),
        SampleFoodUpload(
            id: "yogurt",
            name: "Greek Yogurt Bowl",
            time: "8:16 AM",
            imageName: "FoodYogurt",
            calories: 340,
            protein: 24,
            carbs: 42,
            fats: 9
        ),
        SampleFoodUpload(
            id: "chicken",
            name: "Chicken Rice Bowl",
            time: "6:42 PM",
            imageName: "FoodChickenRice",
            calories: 615,
            protein: 46,
            carbs: 68,
            fats: 18
        )
    ]

    static let exampleTotals = examples.reduce(DailyMacroTotals.zero) { total, sample in
        DailyMacroTotals(
            calories: total.calories + sample.calories,
            proteinGrams: total.proteinGrams + Double(sample.protein),
            carbsGrams: total.carbsGrams + Double(sample.carbs),
            fatGrams: total.fatGrams + Double(sample.fats)
        )
    }
}

private struct SampleFoodEntryRow: View {
    let sample: SampleFoodUpload

    var body: some View {
        HStack(spacing: 12) {
            FoodPhotoThumbnail(imageName: sample.imageName)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(sample.name)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ReconMainChrome.primary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(sample.time)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(ReconMainChrome.secondary)
                        .lineLimit(1)
                }

                FoodUploadMetrics(
                    calories: sample.calories,
                    protein: sample.protein,
                    carbs: sample.carbs,
                    fats: sample.fats
                )
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 94)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sample upload: \(sample.name)")
    }
}

private struct FoodPhotoThumbnail: View {
    let imageName: String

    var body: some View {
        Image(imageName)
            .resizable()
            .scaledToFill()
            .frame(width: 78, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct FoodUploadMetrics: View {
    let calories: Int
    let protein: Int
    let carbs: Int
    let fats: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(ReconMainChrome.primary)
                Text("\(calories.formatted()) calories")
            }

            HStack(spacing: 8) {
                metric(protein, color: .red)
                metric(carbs, color: ReconMainChrome.info)
                metric(fats, color: .orange)
            }
        }
        .font(.system(size: 10, weight: .semibold).monospacedDigit())
        .foregroundStyle(ReconMainChrome.secondary)
    }

    private func metric(_ value: Int, color: Color) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
            Text("\(value)g")
        }
    }
}

private struct FoodEntryThumbnail: View {
    let source: FoodEntrySource
    let tint: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.gradient)

            Circle()
                .fill(Color.white.opacity(0.88))
                .frame(width: 56, height: 56)

            Circle()
                .fill(Color.green.opacity(0.88))
                .frame(width: 19, height: 19)
                .offset(x: -12, y: -9)
            Circle()
                .fill(Color.orange.opacity(0.9))
                .frame(width: 17, height: 17)
                .offset(x: 12, y: -6)
            Circle()
                .fill(Color.red.opacity(0.85))
                .frame(width: 15, height: 15)
                .offset(x: 3, y: 14)

            Image(systemName: sourceIcon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(ReconMainChrome.canvas.opacity(0.72))
        }
        .frame(width: 78, height: 78)
        .accessibilityHidden(true)
    }

    private var sourceIcon: String {
        switch source {
        case .manual: "fork.knife"
        case .photo: "camera.fill"
        case .barcode: "barcode"
        case .text: "text.quote"
        }
    }
}

struct NutritionRailDisplay: Equatable {
    static let empty = NutritionRailDisplay(days: [])

    let levels: [Int]
    let todayIndex: Int
    let trackedDays: Int

    init(
        days: [NutritionAdherenceDay],
        dayCount: Int = 56,
        referenceDate: Date = .now,
        previewToday: Bool = false
    ) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)
        let normalized = Dictionary(uniqueKeysWithValues: days.map {
            (calendar.startOfDay(for: $0.date), $0)
        })

        var renderedLevels = (0..<dayCount).map { offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            return normalized[date]?.level ?? 0
        }

        if renderedLevels.allSatisfy({ $0 == 0 }) {
            let previewLevels = [
                3, 1, 0, 2,
                3, 0, 1, 0,
                2, 4, 0, 3,
                0, 2, 4, 0,
                1, 3, 2, 4
            ]
            for (offset, level) in previewLevels.prefix(dayCount).enumerated() {
                renderedLevels[offset] = level
            }
        }
        if previewToday && !renderedLevels.isEmpty {
            renderedLevels[0] = max(renderedLevels[0], 3)
        }

        levels = renderedLevels
        todayIndex = 0
        trackedDays = levels.filter { $0 > 0 }.count
    }
}

private struct VerticalNutritionConsistencyRail: View {
    let display: NutritionRailDisplay

    private let columnCount = 4
    private let cell: CGFloat = 9
    private let spacing: CGFloat = 3
    private let accent = ReconMainChrome.success

    var body: some View {
        VStack(spacing: 8) {
            Text("Consistency")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(ReconMainChrome.primary)

            Canvas { context, _ in
                for index in display.levels.indices {
                    let column = index % columnCount
                    let row = index / columnCount
                    let rect = CGRect(
                        x: CGFloat(column) * (cell + spacing),
                        y: CGFloat(row) * (cell + spacing),
                        width: cell,
                        height: cell
                    )
                    let path = Path(roundedRect: rect, cornerRadius: 2.2)
                    context.fill(path, with: .color(fillColor(level: display.levels[index])))
                    if index == display.todayIndex {
                        context.stroke(path, with: .color(ReconMainChrome.primary.opacity(0.8)), lineWidth: 1)
                    }
                }
            }
            .frame(
                width: CGFloat(columnCount) * cell + CGFloat(columnCount - 1) * spacing,
                height: 14 * cell + 13 * spacing
            )

            HStack(spacing: 3) {
                Text("\(display.trackedDays)d")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(ReconMainChrome.secondary)
        }
        .padding(.vertical, 10)
        .frame(width: 82)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nutrition consistency, \(display.trackedDays) tracked days")
    }

    private func fillColor(level: Int) -> Color {
        switch level {
        case 1: accent.opacity(0.28)
        case 2: accent.opacity(0.48)
        case 3: accent.opacity(0.70)
        case 4...: accent
        default: ReconMainChrome.border.opacity(0.52)
        }
    }
}

private struct NutritionGridDisplay: Equatable {
    static let empty = NutritionGridDisplay(days: [])

    let levels: [Int]
    let todayIndex: Int?
    let monthLabels: [String]
    let trackedDays: Int
    let goalDays: Int
    let averageAccuracy: Int

    init(days: [NutritionAdherenceDay], weekCount: Int = 20) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let currentWeekStart = calendar.date(
            byAdding: .day,
            value: -((weekday + 5) % 7),
            to: today
        ) ?? today
        let firstWeekStart = calendar.date(
            byAdding: .weekOfYear,
            value: -(weekCount - 1),
            to: currentWeekStart
        ) ?? currentWeekStart
        let normalized = Dictionary(uniqueKeysWithValues: days.map {
            (calendar.startOfDay(for: $0.date), $0)
        })

        var renderedLevels: [Int] = []
        var resolvedTodayIndex: Int?
        var visibleDays: [NutritionAdherenceDay] = []
        renderedLevels.reserveCapacity(weekCount * 7)

        for week in 0..<weekCount {
            let weekStart = calendar.date(byAdding: .weekOfYear, value: week, to: firstWeekStart) ?? firstWeekStart
            for dayOffset in 0..<7 {
                let date = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) ?? weekStart
                let record = normalized[date]
                let isFuture = date > today
                renderedLevels.append(isFuture ? 0 : (record?.level ?? 0))
                if let record, !isFuture {
                    visibleDays.append(record)
                }
                if date == today {
                    resolvedTodayIndex = week * 7 + dayOffset
                }
            }
        }

        let middleWeek = calendar.date(byAdding: .weekOfYear, value: weekCount / 2, to: firstWeekStart) ?? firstWeekStart
        let lastWeek = calendar.date(byAdding: .weekOfYear, value: weekCount - 1, to: firstWeekStart) ?? firstWeekStart
        levels = renderedLevels
        todayIndex = resolvedTodayIndex
        monthLabels = [firstWeekStart, middleWeek, lastWeek].map {
            $0.formatted(.dateTime.month(.abbreviated))
        }
        trackedDays = visibleDays.count
        goalDays = visibleDays.filter { $0.level == 4 }.count
        if visibleDays.isEmpty {
            averageAccuracy = 0
        } else {
            let average = visibleDays.reduce(0) { $0 + $1.accuracy } / Double(visibleDays.count)
            averageAccuracy = Int((average * 100).rounded())
        }
    }
}
