import SwiftUI

/// The manager's home: roster, timesheets needing review, and activity log.
struct ManagerDashboardView: View {
    enum Tab: Hashable { case students, review, attention, activity }

    let manager: Student
    @StateObject private var model = ManagerModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: Tab
    @State private var selectedStudent: Int?
    @State private var columns: NavigationSplitViewVisibility = .all

    init(manager: Student, initialTab: Tab = .students, initialStudentID: Int? = nil) {
        self.manager = manager
        _tab = State(initialValue: initialTab)
        _selectedStudent = State(initialValue: initialStudentID)
    }

    private static var isScreenshotMode: Bool {
        #if DEBUG
        return PreviewScreen.current != nil
        #else
        return false
        #endif
    }

    var body: some View {
        TabView(selection: $tab) {
            // Side by side on iPad; on iPhone this collapses to a list that
            // pushes the selected student.
            NavigationSplitView(columnVisibility: $columns) {
                StudentsListView(model: model, manager: manager, selection: $selectedStudent)
                    .navigationSplitViewColumnWidth(min: 360, ideal: 400, max: 480)
            } detail: {
                if let selectedStudent {
                    ManagedStudentDetailView(
                        model: model, manager: manager, studentID: selectedStudent,
                        onRemoved: { self.selectedStudent = nil }
                    )
                        .id(selectedStudent)
                        .navigationBackground()
                } else {
                    Text("Select a student")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.background.ignoresSafeArea())
                }
            }
            .navigationSplitViewStyle(.balanced)
            .background(Theme.background.ignoresSafeArea())
            .tabItem { Label("Students", systemImage: "person.2") }
            .tag(Tab.students)

            NavigationStack {
                NeedsReviewView(model: model, manager: manager)
            }
            .tabItem { Label("Needs Review", systemImage: "exclamationmark.triangle") }
            .badge(model.needsReview.count)
            .tag(Tab.review)

            NavigationStack {
                NeedsAttentionView(manager: manager)
            }
            .tabItem { Label("Attention", systemImage: "bell") }
            .tag(Tab.attention)

            NavigationStack {
                ActivityLogView(model: model)
            }
            .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
            .tag(Tab.activity)
        }
        .task { await model.load() }
        // Live updates run only while the app is on screen. Coming back to
        // the foreground reconnects, which also refreshes the roster.
        .task(id: scenePhase) {
            guard scenePhase == .active, !Self.isScreenshotMode else { return }
            await TimeclockWatcher.run { [model] in await model.refreshLive() }
        }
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
    let selection: Binding<Int?>?
    let header: () -> Header
    let rows: () -> Rows

    @Environment(\.horizontalSizeClass) private var sizeClass

    init(
        model: ManagerModel, isEmpty: Bool, emptyMessage: String,
        selection: Binding<Int?>? = nil,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder rows: @escaping () -> Rows
    ) {
        self.model = model
        self.isEmpty = isEmpty
        self.emptyMessage = emptyMessage
        self.selection = selection
        self.header = header
        self.rows = rows
    }

    private var hasHeader: Bool { Header.self != EmptyView.self }

    var body: some View {
        List(selection: selection) { rows() }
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
