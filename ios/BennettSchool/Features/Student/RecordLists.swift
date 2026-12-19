import SwiftUI

struct HoursListView: View {
    let rows: [CombinedHourRow]

    var body: some View {
        RecordList(title: "Hours", isEmpty: rows.isEmpty, emptyMessage: "No hours recorded.") {
            ForEach(rows) { row in
                HStack(spacing: 12) {
                    Text(Format.simpleDate(row.date))
                        .foregroundStyle(Theme.cream)
                    Badge(text: row.kind.rawValue, color: row.kind == .de ? Theme.blush : Theme.sage)
                    Spacer()
                    Text("\(Format.hours(row.hours)) h")
                        .foregroundStyle(Theme.cream)
                        .monospacedDigit()
                }
                .listRowBackground(Theme.surface)
            }
        }
    }
}

struct GradesListView: View {
    enum Style { case letter, percentage }

    let title: String
    let grades: [GradeEntry]
    let style: Style

    var body: some View {
        RecordList(
            title: title,
            isEmpty: grades.isEmpty,
            emptyMessage: style == .letter ? "No exam grades recorded yet." : "No WS grades recorded yet."
        ) {
            ForEach(grades) { grade in
                GradeRowView(grade: grade, style: style)
                    .listRowBackground(Theme.surface)
            }
        }
    }
}

/// One grade: project, category and date on the left, score on the right.
struct GradeRowView: View {
    let grade: GradeEntry
    let style: GradesListView.Style

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(grade.project ?? "—")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                Text([grade.category, Format.simpleDate(grade.date)].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                if let notes = grade.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 8)
            scoreView(grade.score)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func scoreView(_ score: Double) -> some View {
        switch style {
        case .letter:
            let letter = Format.scoreToLetter(score)
            VStack(spacing: 3) {
                Text(letter)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(letterColor(letter), in: Circle())
                Text(Format.plainNumber(score))
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Grade \(letter), score \(Format.plainNumber(score))")
        case .percentage:
            Text("\(Format.hours(score, precision: 1))%")
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(score >= 90 ? Theme.sage : score >= 60 ? Theme.cream : Theme.error)
        }
    }

    private func letterColor(_ letter: String) -> Color {
        switch letter {
        case "A": return Theme.sage
        case "B": return Color(hex: 0x4A78C2)
        case "C": return Color(hex: 0xB7791F)
        case "D": return Theme.muted
        default: return Theme.error
        }
    }
}

struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
    }
}

/// Shared list chrome: brand background, width cap on iPad, empty state.
private struct RecordList<Rows: View>: View {
    let title: String
    let isEmpty: Bool
    let emptyMessage: String
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        Group {
            if isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List { rows() }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: Theme.contentWidth)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
