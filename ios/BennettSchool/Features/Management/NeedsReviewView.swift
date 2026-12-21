import SwiftUI

/// Timesheets the nightly job closed automatically. Marking one reviewed
/// accepts the recorded times and clears it from this list.
struct NeedsReviewView: View {
    @ObservedObject var model: ManagerModel
    let manager: Student
    @State private var search = ""
    @State private var working: Set<String> = []

    private var filtered: [NeedsReviewEntry] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return model.needsReview }
        return model.needsReview.filter { $0.studentName.lowercased().contains(query) }
    }

    var body: some View {
        ManagementList(model: model, isEmpty: filtered.isEmpty, emptyMessage: "Nothing needs review.") {
            ForEach(filtered) { entry in
                row(entry)
                    .listRowBackground(Theme.surface)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Reviewed", systemImage: "checkmark") { markReviewed(entry) }
                            .tint(Theme.sage)
                    }
            }
        }
        .searchable(text: $search, prompt: "Search by name")
        .navigationTitle("Needs Review")
    }

    private func row(_ entry: NeedsReviewEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.titleCase(entry.studentName))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                Spacer(minLength: 8)
                Text("\(Format.hours(entry.hoursWorked ?? 0, precision: 1)) hrs")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                    .monospacedDigit()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("\(Format.simpleDate(entry.date)) · \(Format.punchTime(entry.clockIn)) – \(Format.punchTime(entry.clockOut))")
                if let brk = entry.reviewBreak {
                    Text("Break \(Format.punchTime(brk.breakStart)) – \(Format.punchTime(brk.breakEnd))")
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.muted)

            HStack(spacing: 6) {
                ForEach(entry.issues, id: \.self) { issue in
                    Badge(text: issue, color: Theme.blush)
                }
                Spacer(minLength: 8)
                Button {
                    markReviewed(entry)
                } label: {
                    if working.contains(entry.id) {
                        ProgressView()
                    } else {
                        Text("Mark Reviewed")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(working.contains(entry.id))
            }
        }
        .padding(.vertical, 4)
    }

    private func markReviewed(_ entry: NeedsReviewEntry) {
        guard !working.contains(entry.id) else { return }
        working.insert(entry.id)
        Task { @MainActor in
            await model.markReviewed(entry, by: manager)
            working.remove(entry.id)
        }
    }
}
