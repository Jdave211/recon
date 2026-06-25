import SwiftUI

struct MetricCard<Content: View>: View {
    var title: String
    var value: String
    var footnote: String
    @ViewBuilder var content: Content

    init(title: String, value: String, footnote: String, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.title = title
        self.value = value
        self.footnote = footnote
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.title2.bold())
                .contentTransition(.numericText())
            if !footnote.isEmpty {
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct MacroBar: View {
    var label: String
    var current: Double
    var target: Double
    var unit: String
    var tint: Color

    private var progress: Double {
        guard target > 0 else { return 0 }
        return min(current / target, 1.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(Int(current.rounded())) / \(Int(target.rounded())) \(unit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.tertiary)
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * progress)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

struct EmptyState: View {
    var systemImage: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

struct PlanOverviewCard: View {
    var plan: CutBulkPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(plan.goal.title) plan")
                        .font(.headline)
                    Text(plan.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(plan.targetMacros.calories.formatted())
                    .font(.title2.bold())
                Text("kcal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                PlanStat(title: "Maint.", value: "\(plan.maintenanceCalories)")
                PlanStat(title: "Week", value: "\(plan.timeline.currentWeek)/\(plan.timeline.effectiveWeeks)")
                PlanStat(title: "Protein", value: "\(plan.weeklyAverageMacros.proteinGrams)g")
                PlanStat(title: "Status", value: plan.timeline.safetyStatus.title)
            }

            VStack(alignment: .leading, spacing: 8) {
                Label(
                    "\(abs(plan.weeklyWeightChangePounds), specifier: "%.1f") lb/week target",
                    systemImage: plan.goal == .cut ? "arrow.down.forward.circle" : "arrow.up.forward.circle"
                )
                Label(
                    "\(plan.timeline.targetWeightPounds, specifier: "%.1f") lb target by \(plan.timeline.estimatedCompletionDate, style: .date)",
                    systemImage: "flag.checkered"
                )
                Label("Review after \(plan.adjustmentWindowDays) days of weight and macro data", systemImage: "calendar.badge.clock")
                if plan.timeline.safetyStatus != .recommended {
                    Label(plan.timeline.safetyNote, systemImage: plan.timeline.safetyStatus == .unsafe ? "xmark.octagon" : "exclamationmark.triangle")
                }
            }
            .font(.caption)
            .foregroundStyle(plan.timeline.safetyStatus == .unsafe ? .red : .secondary)

            HStack(spacing: 8) {
                PlanStat(title: "Train day", value: "\(plan.trainingDayMacros.calories)")
                PlanStat(title: "Rest day", value: "\(plan.restDayMacros.calories)")
                PlanStat(title: "Carbs", value: "\(plan.weeklyAverageMacros.carbsGrams)g")
                PlanStat(title: "Fat", value: "\(plan.weeklyAverageMacros.fatGrams)g")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct PlanStat: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct PlanGuidanceCard: View {
    var title: String
    var items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .padding(.top, 2)
                    Text(item)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
