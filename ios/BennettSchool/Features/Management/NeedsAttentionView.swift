import SwiftUI

/// Problems the nightly check found with a student's day: no clock-in, no
/// clock-out, a missing punch photo. A manager resolves each one once it
/// has been dealt with.
struct NeedsAttentionView: View {
    let manager: Student

    @State private var filter: AttentionType?
    @State private var items: [AttentionItem]?
    @State private var counts: [AttentionType: Int]?
    @State private var failed = false
    @State private var search = ""
    @State private var working: Set<String> = []
    @State private var confirmingResolveAll = false
    @State private var resolvingAll = false
    @State private var notice: String?

    private var visible: [AttentionItem] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard let items, !query.isEmpty else { return items ?? [] }
        return items.filter { $0.studentName.lowercased().contains(query) }
    }

    /// Open items matching the filter, when the server has told us.
    private var total: Int? {
        guard let counts else { return nil }
        if let filter { return counts[filter] }
        return counts.values.reduce(0, +)
    }

    /// More items are open than one request loads.
    private var truncated: Bool { (items?.count ?? 0) >= API.attentionPageSize }

    var body: some View {
        List {
            ForEach(Sections.byDate(visible, date: \.date)) { day in
                Section {
                    ForEach(day.items) { item in
                        row(item)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Resolve", systemImage: "checkmark") { resolve(item) }
                                    .tint(Theme.sage)
                            }
                    }
                } header: {
                    SectionHeader(title: day.title)
                }
                .listRowBackground(Theme.surface)
            }
            if truncated && search.isEmpty {
                Section {
                    Text("Showing the newest \(API.attentionPageSize). Resolve some, or filter by type, to see older ones.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .listRowBackground(Color.clear)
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
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Show", selection: $filter) {
                        Text(label("All Types", count: counts?.values.reduce(0, +))).tag(AttentionType?.none)
                        ForEach(AttentionType.allCases) { type in
                            Text(label(type.label, count: counts?[type])).tag(AttentionType?.some(type))
                        }
                    }
                } label: {
                    Image(systemName: filter == nil
                          ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .accessibilityLabel("Filter by type")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if resolvingAll {
                    ProgressView()
                } else {
                    Button("Resolve All") { confirmingResolveAll = true }
                        .disabled((items ?? []).isEmpty)
                }
            }
        }
        .confirmationDialog(resolveAllTitle, isPresented: $confirmingResolveAll, titleVisibility: .visible) {
            Button("Resolve All", role: .destructive, action: resolveAll)
        } message: {
            Text("This includes items not shown on screen. It cannot be undone in the app.")
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task(id: filter) { await load() }
    }

    private var title: String {
        guard let total else { return "Needs Attention" }
        return "Needs Attention (\(total.formatted()))"
    }

    private func label(_ text: String, count: Int?) -> String {
        count.map { "\(text) (\($0.formatted()))" } ?? text
    }

    private var resolveAllTitle: String {
        let kind = filter.map { "“\($0.label)” " } ?? ""
        if let total {
            return total == 1 ? "Resolve the 1 open \(kind)item?" : "Resolve all \(total.formatted()) open \(kind)items?"
        }
        return "Resolve every open \(kind)item?"
    }

    @ViewBuilder
    private var status: some View {
        if items == nil && !failed {
            ProgressView().tint(Theme.blush)
        } else if visible.isEmpty {
            Text(items == nil ? "Failed to load needs attention items. Pull down to try again." : "Nothing needs attention.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(32)
        }
    }

    private func row(_ item: AttentionItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.titleCase(item.studentName))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(1)
                Text(item.typeLabel)
                    .font(.footnote)
                    .foregroundStyle(Theme.blush)
                if let description = item.description, !description.isEmpty {
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 8)
            Button {
                resolve(item)
            } label: {
                if working.contains(item.id) {
                    ProgressView()
                } else {
                    Text("Resolve")
                }
            }
            .buttonStyle(.bordered)
            .disabled(working.contains(item.id) || resolvingAll)
        }
        .padding(.vertical, 2)
    }

    // ── Loading and actions ───────────────────────────────────────────────

    private func load() async {
        let requested = filter
        // Counts are a nicety; the list still works without them.
        async let fresh = try? API.countAttention()
        do {
            let loaded = try await API.fetchAttention(type: requested)
            guard requested == filter, !Task.isCancelled else { return }
            items = loaded
            failed = false
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
        if let fresh = await fresh, !Task.isCancelled { counts = fresh }
    }

    private func resolve(_ item: AttentionItem) {
        guard !working.contains(item.id), !resolvingAll else { return }
        working.insert(item.id)
        Task { @MainActor in
            defer { working.remove(item.id) }
            do {
                try await API.resolveAttention(id: item.id)
                items?.removeAll { $0.id == item.id }
                if let type = AttentionType(rawValue: item.type), let count = counts?[type] {
                    counts?[type] = max(count - 1, 0)
                }
                API.audit(
                    .attentionResolved, actor: manager, targetName: item.studentName, targetRecord: item.id,
                    description: "Resolved \"\(item.typeLabel)\" for \(Format.titleCase(item.studentName))"
                )
                // Bring in older items once the loaded page runs low.
                if truncated == false, (items?.isEmpty ?? false), (total ?? 0) > 0 { await load() }
            } catch {
                notice = "Failed to resolve item."
            }
        }
    }

    private func resolveAll() {
        let type = filter
        let known = total
        resolvingAll = true
        Task { @MainActor in
            defer { resolvingAll = false }
            do {
                try await API.resolveAllAttention(type: type)
                let amount = known.map { "\($0.formatted()) Needs Attention item\($0 == 1 ? "" : "s")" }
                    ?? "all Needs Attention items"
                let kind = type.map { " (\($0.label))" } ?? ""
                API.audit(.attentionResolveAll, actor: manager, description: "Resolved \(amount)\(kind)")
                await load()
            } catch {
                notice = "Failed to resolve items."
            }
        }
    }
}
