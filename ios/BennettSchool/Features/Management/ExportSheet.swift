import SwiftUI

/// A calendar month a manager can export.
struct ExportMonth: Hashable, Identifiable {
    let year: Int
    let month: Int   // 1–12

    var id: String { String(format: "%04d-%02d", year, month) }
    var fileName: String { "bennett_\(id).xlsx" }

    var title: String {
        let date = Calendar.current.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: date)
    }

    /// This month and the ones before it, newest first. Future months are
    /// never offered, so they cannot be exported.
    static func recent(_ count: Int = 24, now: Date = Date()) -> [ExportMonth] {
        let calendar = Calendar.current
        return (0..<count).compactMap { back in
            guard let date = calendar.date(byAdding: .month, value: -back, to: now) else { return nil }
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard let year = parts.year, let month = parts.month else { return nil }
            return ExportMonth(year: year, month: month)
        }
    }
}

/// Downloads a month's attendance workbook, then offers it to share or save.
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let months = ExportMonth.recent()
    @State private var selected = ExportMonth.recent(1)[0]
    @State private var loading = false
    @State private var error: String?
    @State private var file: ExportedFile?

    private struct ExportedFile: Equatable {
        let month: ExportMonth
        let url: URL
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Month", selection: $selected) {
                        ForEach(months) { Text($0.title).tag($0) }
                    }
                    .disabled(loading)
                } footer: {
                    Text("Creates an Excel workbook of each student's hours for the month.")
                }
                .listRowBackground(Theme.surface)

                if let error {
                    Section {
                        ErrorText(message: error)
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    if let file, file.month == selected {
                        ShareLink(item: file.url) {
                            Label("Share or Save \(file.month.fileName)", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        Button(action: export) {
                            LoadingLabel(title: "Export", loading: loading)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(loading)
                        .listRowInsets(EdgeInsets())
                    }
                }
                .listRowBackground(file?.month == selected ? Theme.surface : Color.clear)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Export Attendance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(file == nil ? "Cancel" : "Done") { dismiss() }
                }
            }
            .interactiveDismissDisabled(loading)
            .onChange(of: selected) { error = nil }
        }
    }

    private func export() {
        let month = selected
        error = nil
        loading = true
        Task { @MainActor in
            defer { loading = false }
            do {
                let data = try await API.exportAttendance(month: month.month, year: month.year)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(month.fileName)
                try data.write(to: url, options: .atomic)
                file = ExportedFile(month: month, url: url)
            } catch {
                self.error = "Export failed. Please try again."
            }
        }
    }
}
