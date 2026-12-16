import CoachAI
import FormEngine
import SwiftUI

/// Weekly plan, shown as a sheet. Made when the sheet opens or when the user asks for a new one.
struct WeeklyPlanView: View {
    let profile: CoachProfile
    let model: any CoachLanguageModel

    @Environment(\.workoutHistory) private var history
    @Environment(\.dismiss) private var dismiss
    @State private var plan: WeeklyPlan?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let plan {
                    content(plan)
                        .padding()
                } else {
                    ProgressView("Составляю план…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                }
            }
            .navigationTitle("План на неделю")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть", systemImage: "xmark") { dismiss() }
                }
                // The template always gives the same plan, so regenerating makes sense only if the model was asked.
                if let plan, plan.source == .cloud || plan.fallbackReason != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Составить заново", systemImage: "arrow.clockwise") { self.plan = nil }
                    }
                }
            }
        }
        // Runs again when the plan is cleared and is cancelled together with the sheet.
        .task(id: plan == nil) {
            guard plan == nil else { return }
            // Throws only when cancelled, and then there is nobody to show the plan to.
            if let made = try? await CoachPlanService(model: model).makePlan(for: profile, history: history) {
                plan = made
            }
        }
    }

    private func content(_ plan: WeeklyPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(profileText)
                    .font(.headline)
                Text(historyText(plan))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(plan.days) { day in
                PlanDayCard(day: day)
            }
            Text(plan.note)
                .font(.footnote)
                .foregroundStyle(.secondary)
            CoachSourceLabel(source: plan.source, fallbackReason: plan.fallbackReason)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var profileText: String {
        let goal = TrainingGoal(rawValue: profile.goal.rawValue)?.title ?? ""
        let level = TrainingLevel(rawValue: profile.level.rawValue)?.title ?? ""
        return String(localized: "Цель: \(goal.lowercased()) · Уровень: \(level.lowercased())")
    }

    private func historyText(_ plan: WeeklyPlan) -> String {
        plan.historySetCount == 0
            ? String(localized: "Пока без истории. Сделай несколько подходов, и план учтёт твою технику.")
            : String(localized: "Учтены последние подходы: \(plan.historySetCount)")
    }
}

private struct PlanDayCard: View {
    let day: WeeklyPlan.Day

    @ScaledMetric private var symbolWidth: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Self.weekdayName(day.weekday))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(day.focus)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(day.exercises) { item in
                // Falls back to two lines when large text does not fit on one.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        name(item)
                        Spacer()
                        amount(item)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        name(item)
                        amount(item)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.exercise.displayName): подходов \(item.sets), повторений \(item.reps)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
    }

    private func name(_ item: WeeklyPlan.Item) -> some View {
        HStack(spacing: 10) {
            // The symbols differ in width; a common frame keeps the names aligned.
            Image(systemName: item.exercise.symbolName)
                .frame(width: symbolWidth)
            Text(item.exercise.displayName)
        }
    }

    private func amount(_ item: WeeklyPlan.Item) -> some View {
        Text("\(item.sets) × \(item.reps) повт.")
            .font(.body.weight(.semibold).monospacedDigit())
    }

    private static func weekdayName(_ weekday: Int) -> String {
        // The calendar counts from Sunday, plans from Monday.
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.current.locale
        let names = calendar.standaloneWeekdaySymbols
        return (1...7).contains(weekday) ? names[weekday % 7].localizedCapitalized : ""
    }
}

#Preview {
    WeeklyPlanView(profile: CoachProfile(), model: UnavailableCoachModel())
}
