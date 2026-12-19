#if DEBUG
import SwiftUI

/// Shows the single screen requested by `-uiPreview`, for CI screenshots.
struct PreviewRoot: View {
    let screen: PreviewScreen

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        case .login:
            LoginView()
        case .setPassword:
            SetPasswordView(student: PreviewData.student)
        case .dashboard:
            StudentDashboardView(student: PreviewData.student)
        case .hours:
            PreviewDashboardLoader { HoursListView(rows: $0.combinedHours) }
        case .examGrades:
            PreviewDashboardLoader { GradesListView(title: "Exam Grades", grades: $0.examGrades, style: .letter) }
        case .wsGrades:
            PreviewDashboardLoader { GradesListView(title: "WS Grades", grades: $0.wsGrades, style: .percentage) }
        case .changePin:
            ChangePinView(student: PreviewData.student) { _ in }
        case .manager:
            ManagerDashboardView(manager: PreviewData.manager)
        case .managerReview:
            ManagerDashboardView(manager: PreviewData.manager, initialTab: .review)
        case .managerActivity:
            ManagerDashboardView(manager: PreviewData.manager, initialTab: .activity)
        case .managerStudent:
            PreviewManagedStudent()
        case .kioskLocked, .kioskPin, .kioskActions, .kioskSuccess:
            KioskView()
        }
    }
}

/// Opens the first student on the sample roster in the manager's detail screen.
private struct PreviewManagedStudent: View {
    @StateObject private var model = ManagerModel()

    var body: some View {
        NavigationStack {
            ManagedStudentDetailView(model: model, manager: PreviewData.manager, studentID: PreviewData.student.homebaseID)
        }
        .task { await model.load() }
    }
}

/// Loads the sample dashboard through the real API code, then shows a detail
/// screen the way it appears when pushed from the dashboard.
private struct PreviewDashboardLoader<Content: View>: View {
    @ViewBuilder let content: (StudentDashboard) -> Content
    @State private var data: StudentDashboard?

    var body: some View {
        NavigationStack {
            if let data {
                content(data)
            } else {
                ProgressView()
            }
        }
        .task { data = try? await API.fetchDashboard(PreviewData.student.homebaseID) }
    }
}
#endif
