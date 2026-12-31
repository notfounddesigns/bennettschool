import SwiftUI

/// How the compare list is ordered.
enum CompareSort: String, CaseIterable, Identifiable {
    case date, student, difference

    var id: String { rawValue }

    var label: String {
        switch self {
        case .date: return "Newest First"
        case .student: return "Student Name"
        case .difference: return "Largest Difference"
        }
    }
}

extension CompareRow {
    /// Filters by name, optionally drops days Homebase never recorded, and
    /// orders what is left.
    static func apply(_ rows: [CompareRow], search: String, onlyHomebaseDays: Bool, sort: CompareSort) -> [CompareRow] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let visible = rows.filter {
            (!onlyHomebaseDays || $0.hasHomebaseRecord) && (query.isEmpty || $0.name.lowercased().contains(query))
        }
        func byDate(_ a: CompareRow, _ b: CompareRow) -> Bool {
            a.date != b.date ? a.date > b.date : a.name.lowercased() < b.name.lowercased()
        }
        switch sort {
        case .date:
            return visible.sorted(by: byDate)
        case .student:
            return visible.sorted { a, b in
                let (x, y) = (a.name.lowercased(), b.name.lowercased())
                return x != y ? x < y : a.date > b.date
            }
        case .difference:
            return visible.sorted { a, b in
                abs(a.difference) != abs(b.difference) ? abs(a.difference) > abs(b.difference) : byDate(a, b)
            }
        }
    }
}

/// Each student's daily timeclock hours beside the hours Homebase recorded,
/// so a manager can spot where the two disagree.
struct CompareView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("compare_sort") private var sortRaw = CompareSort.date.rawValue
    @AppStorage("compare_only_homebase_days") private var onlyHomebaseDays = true
    @State private var rows: [CompareRow]?
    @State private var failed = false
    @State private var search = ""

    private var sort: CompareSort { CompareSort(rawValue: sortRaw) ?? .date }

    private var visible: [CompareRow] {
        CompareRow.apply(rows ?? [], search: search, onlyHomebaseDays: onlyHomebaseDays, sort: sort)
    }

    var body: some View {
        NavigationStack {
            List {
                if !visible.isEmpty {
                    Section {
                        ForEach(visible) { row in
                            CompareRowView(row: row)
                        }
                    } header: {
                        SectionHeader(title: summary, detail: "Timeclock / Homebase")
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .overlay { status }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .refreshable { await load() }
            .searchable(text: $search, prompt: "Search by name")
            .navigationTitle("Compare with Homebase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $sortRaw) {
                            ForEach(CompareSort.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        Toggle("Only Days Homebase Recorded", isOn: $onlyHomebaseDays)
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .accessibilityLabel("Sort and filter")
                    }
                }
            }
            .task { await load() }
        }
    }

    private var summary: String {
        let differing = visible.filter { !$0.matches }.count
        let days = visible.count == 1 ? "1 day" : "\(visible.count) days"
        return differing == 0 ? "\(days), all match" : "\(days), \(differing) differ"
    }

    @ViewBuilder
    private var status: some View {
        if rows == nil && !failed {
            ProgressView().tint(Theme.blush)
        } else if visible.isEmpty {
            Text(emptyMessage)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(32)
        }
    }

    private var emptyMessage: String {
        if failed && rows == nil { return "Failed to load compare data. Pull down to try again." }
        if !(rows ?? []).isEmpty && onlyHomebaseDays && search.isEmpty {
            return "Homebase has no hours for any of these days. Turn off Only Days Homebase Recorded to see every day."
        }
        return "No records found."
    }

    private func load() async {
        do {
            rows = try await API.fetchCompare()
            failed = false
        } catch is CancellationError {
            // A refresh was interrupted; keep what is on screen.
        } catch {
            failed = true
        }
    }
}

private struct CompareRowView: View {
    let row: CompareRow

    private var color: Color {
        if row.matches { return Theme.sage }
        return row.difference > 0 ? Theme.blush : Theme.error
    }

    private var differenceText: String {
        if row.matches { return "Match" }
        return (row.difference > 0 ? "+" : "−") + Format.hours(abs(row.difference))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Format.titleCase(row.name))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(1)
                Text(Format.simpleDate(row.date))
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(differenceText)
                    .font(.body.weight(.medium))
                    .foregroundStyle(color)
                Text("\(Format.hours(row.timeclockHours)) / \(row.hasHomebaseRecord ? Format.hours(row.homebaseHours) : "—")")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let homebase = row.hasHomebaseRecord ? "\(Format.hours(row.homebaseHours)) hours" : "nothing"
        let verdict = row.matches
            ? "They match."
            : "The timeclock is \(Format.hours(abs(row.difference))) hours \(row.difference > 0 ? "higher" : "lower")."
        return "\(Format.titleCase(row.name)), \(Format.simpleDate(row.date)). "
            + "Timeclock \(Format.hours(row.timeclockHours)) hours, Homebase \(homebase). \(verdict)"
    }
}
