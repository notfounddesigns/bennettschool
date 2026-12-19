import SwiftUI

/// The most recent actions recorded in the audit log, newest first.
struct ActivityLogView: View {
    @ObservedObject var model: ManagerModel

    var body: some View {
        ManagementList(model: model, isEmpty: model.auditLog.isEmpty, emptyMessage: "No activity recorded yet.") {
            ForEach(model.auditLog) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.actionLabel)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.cream)
                    if let description = record.description, !description.isEmpty {
                        Text(description)
                            .font(.footnote)
                            .foregroundStyle(Theme.cream.opacity(0.8))
                    }
                    Text(byline(record))
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 2)
                .listRowBackground(Theme.surface)
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Activity")
    }

    private func byline(_ record: AuditLogRecord) -> String {
        var parts: [String] = []
        if let actor = record.actorName, !actor.isEmpty { parts.append(Format.titleCase(actor)) }
        if let date = Format.timestamp(record.createdAt) { parts.append(Format.dateTime(date)) }
        return parts.joined(separator: " · ")
    }
}
