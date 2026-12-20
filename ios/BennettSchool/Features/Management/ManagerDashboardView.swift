import SwiftUI

/// The manager's home: roster, timesheets needing review, and activity log.
struct ManagerDashboardView: View {
    enum Tab: Hashable { case students, review, activity }

    let manager: Student
    @StateObject private var model = ManagerModel()
    @State private var tab: Tab

    init(manager: Student, initialTab: Tab = .students) {
        self.manager = manager
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                StudentsListView(model: model, manager: manager)
            }
            .tabItem { Label("Students", systemImage: "person.2") }
            .tag(Tab.students)

            NavigationStack {
                NeedsReviewView(model: model, manager: manager)
            }
            .tabItem { Label("Needs Review", systemImage: "exclamationmark.triangle") }
            .badge(model.needsReview.count)
            .tag(Tab.review)

            NavigationStack {
                ActivityLogView(model: model)
            }
            .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
            .tag(Tab.activity)
        }
        .task { await model.load() }
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// Shared chrome for the management lists: brand background, a width cap on
/// iPad, pull to refresh, and loading / empty states. An optional header
/// stays pinned above the rows, so only the table scrolls.
struct ManagementList<Header: View, Rows: View>: View {
    @ObservedObject var model: ManagerModel
    let isEmpty: Bool
    let emptyMessage: String
    let header: () -> Header
    let rows: () -> Rows

    @Environment(\.horizontalSizeClass) private var sizeClass

    init(
        model: ManagerModel, isEmpty: Bool, emptyMessage: String,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder rows: @escaping () -> Rows
    ) {
        self.model = model
        self.isEmpty = isEmpty
        self.emptyMessage = emptyMessage
        self.header = header
        self.rows = rows
    }

    private var hasHeader: Bool { Header.self != EmptyView.self }

    var body: some View {
        List { rows() }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, hasHeader ? 4 : nil, for: .scrollContent)
            .overlay {
                if !model.hasLoaded && model.loading {
                    ProgressView().tint(Theme.blush)
                } else if model.hasLoaded && isEmpty {
                    Text(emptyMessage)
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if hasHeader {
                    header()
                        // Lines the header up with the inset rows below it.
                        .padding(.horizontal, sizeClass == .regular ? 20 : 16)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                        .frame(maxWidth: .infinity)
                        .background(Theme.background)
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .refreshable { await model.load() }
    }
}

extension ManagementList where Header == EmptyView {
    init(
        model: ManagerModel, isEmpty: Bool, emptyMessage: String,
        @ViewBuilder rows: @escaping () -> Rows
    ) {
        self.init(model: model, isEmpty: isEmpty, emptyMessage: emptyMessage, header: { EmptyView() }, rows: rows)
    }
}

extension ClockStatus {
    var label: String {
        switch self {
        case .clockedIn: return "Clocked In"
        case .onBreak: return "On Break"
        case .clockedOut: return "Clocked Out"
        }
    }

    var color: Color {
        switch self {
        case .clockedIn: return Theme.sage
        case .onBreak: return Theme.blush
        case .clockedOut: return Theme.muted
        }
    }
}

extension Format {
    /// A punch time such as "8:58 AM", or a dash when there is none.
    static func punchTime(_ raw: String?) -> String {
        guard let date = timestamp(raw) else { return "—" }
        return time(date)
    }
}
