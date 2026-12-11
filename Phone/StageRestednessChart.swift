import Charts
import MorningCheckCore
import SwiftUI

extension DayBreakPalette {
    /// A stage keeps one color across the page, so the ring, the dots and the rows share a legend.
    func color(for stage: SleepStage) -> Color {
        series[(SleepStage.allCases.firstIndex(of: stage) ?? 0) % series.count]
    }
}

/// Rated mornings that have a last recorded sleep stage, drawn two ways.
///
/// The ring shows parts of a whole: how the mornings divide between the stages. Restedness is a
/// 1–5 rating, not a share of anything, so it is drawn as counts on one shared scale with each
/// stage's median marked. Every dot is real mornings; nothing is averaged into a slice.
struct StageRestednessChart: View {
    let summary: WakeStageComparison
    @Environment(\.dayBreakPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let levels = Array(1...Restedness.allCases.count)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            split
            distribution
        }
    }

    // MARK: How the mornings divide between stages

    private var split: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 20))
        return layout {
            Chart(summary.groups) { group in
                SectorMark(angle: .value("Mornings", group.count), innerRadius: .ratio(0.66), angularInset: 1.5)
                    .cornerRadius(2)
                    .foregroundStyle(palette.color(for: group.stage))
                    .accessibilityLabel(group.stage.label)
                    .accessibilityValue("\(Self.mornings(group.count)) of \(summary.matched)")
            }
            .chartLegend(.hidden)
            .chartBackground { _ in
                VStack(spacing: 0) {
                    Text(summary.matched, format: .number).font(palette.numberSectionFont).foregroundStyle(palette.ink)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(summary.matched == 1 ? "morning" : "mornings").font(.caption).foregroundStyle(palette.muted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: 72)
                // The hole has a fixed size, so its text stops growing here. The line above the ring
                // gives the same count at any text size.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityHidden(true)
            }
            .frame(width: 128, height: 128)
            .accessibilityIdentifier("wake-stage-ring")
            VStack(alignment: .leading, spacing: 10) {
                Text("Last stage before your check-in").font(.footnote).foregroundStyle(palette.muted)
                ForEach(summary.groups) { group in
                    HStack(spacing: 8) {
                        Circle().fill(palette.color(for: group.stage)).frame(width: 10, height: 10)
                        Text(group.stage.label).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text(Self.mornings(group.count)).font(.subheadline.monospacedDigit()).foregroundStyle(palette.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The ring's own segments already say this to VoiceOver.
            .accessibilityHidden(true)
        }
    }

    // MARK: The ratings behind each stage

    private var distribution: some View {
        let largest = summary.groups.flatMap(\.restednessCounts).max() ?? 1
        // Dot area is proportional to the number of mornings, and the largest dot always fits its row.
        let unit = min(110, 420 / Double(max(largest, 1)))
        let rowHeight: CGFloat = typeSize.isAccessibilitySize ? 58 : 44
        return VStack(alignment: .leading, spacing: 8) {
            Text("How rested you felt, by stage").font(.subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(summary.groups) { group in
                    HStack(spacing: 12) {
                        labelColumn.overlay(alignment: .leading) {
                            Text(group.stage.label).font(.footnote.weight(.semibold)).accessibilityHidden(true)
                        }
                        ratings(for: group, unit: unit).frame(height: rowHeight)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(group.stage.label) ratings")
                            .accessibilityValue(Self.spoken(group))
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    labelColumn
                    scale.accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("wake-stage-distribution")
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5).fill(palette.ink).frame(width: 3, height: 10).frame(width: 10)
                    Text("Line: the median rating for that stage")
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(palette.muted).frame(width: 8, height: 8).frame(width: 10)
                    Text("Dot: mornings with that rating. A larger dot is more mornings.")
                }
            }
            .font(.footnote).foregroundStyle(palette.muted)
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
        }
    }

    /// As wide as the longest stage name, so every row's scale starts on the same line.
    private var labelColumn: some View {
        ZStack(alignment: .leading) {
            ForEach(summary.groups) { group in Text(group.stage.label) }
        }
        .font(.footnote.weight(.semibold))
        .hidden()
    }

    /// One stage: a dot at each rating it received, sized by the number of mornings, and a line at the median.
    private func ratings(for group: WakeStageComparison.Group, unit: Double) -> some View {
        GeometryReader { geometry in
            let step = geometry.size.width / CGFloat(Self.levels.count)
            let middle = geometry.size.height / 2
            ZStack {
                Rectangle().fill(palette.rule).frame(height: 1).position(x: geometry.size.width / 2, y: middle)
                ForEach(Self.levels, id: \.self) { level in
                    Rectangle().fill(palette.rule).frame(width: 1)
                        .position(x: Self.center(of: Double(level), step: step), y: middle)
                }
                // Drawn under the dots and taller than the largest one, so it shows above and below
                // a dot it crosses and leaves that dot's size readable.
                RoundedRectangle(cornerRadius: 1.5).fill(palette.ink).frame(width: 3, height: min(36, geometry.size.height - 8))
                    .position(x: Self.center(of: group.medianRestedness, step: step), y: middle)
                ForEach(Self.levels, id: \.self) { level in
                    let count = group.restednessCounts.indices.contains(level - 1) ? group.restednessCounts[level - 1] : 0
                    if count > 0 {
                        let diameter = 2 * (unit * Double(count) / .pi).squareRoot()
                        Circle().fill(palette.color(for: group.stage)).frame(width: diameter, height: diameter)
                            .position(x: Self.center(of: Double(level), step: step), y: middle)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The 1–5 scale under the rows, on the same columns as the dots.
    private var scale: some View {
        VStack(spacing: 2) {
            GeometryReader { geometry in
                let step = geometry.size.width / CGFloat(Self.levels.count)
                ForEach(Self.levels, id: \.self) { level in
                    Text("\(level)").font(palette.axisFont).foregroundStyle(palette.muted).fixedSize()
                        .position(x: Self.center(of: Double(level), step: step), y: geometry.size.height / 2)
                }
            }
            .frame(height: typeSize.isAccessibilitySize ? 28 : 18)
            if typeSize.isAccessibilitySize {
                Text("1 is not at all rested, 5 is very well rested").frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top) {
                    Text("Not at all")
                    Spacer(minLength: 8)
                    Text("Very well")
                }
            }
        }
        .font(.caption).foregroundStyle(palette.muted)
        .frame(maxWidth: .infinity)
    }

    private static func center(of rating: Double, step: CGFloat) -> CGFloat {
        (CGFloat(rating) - 0.5) * step
    }

    static func mornings(_ count: Int) -> String {
        count == 1 ? "1 morning" : "\(count) mornings"
    }

    private static func spoken(_ group: WakeStageComparison.Group) -> String {
        let median = group.medianRestedness.formatted(.number.precision(.fractionLength(0...1)))
        let parts = zip(levels, group.restednessCounts).compactMap { level, count in
            count > 0 ? "restedness \(level): \(mornings(count))" : nil
        }
        return (parts + ["median \(median) of 5"]).joined(separator: ", ")
    }
}
