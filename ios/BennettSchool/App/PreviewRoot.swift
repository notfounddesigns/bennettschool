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
        case .login, .loginBiometric:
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
            ManagerDashboardView(manager: PreviewData.manager, initialStudentID: PreviewData.student.homebaseID)
        case .managerAttention:
            ManagerDashboardView(manager: PreviewData.manager, initialTab: .attention)
        case .managerAddEntry:
            EntryEditorSheet(student: PreviewData.student, manager: PreviewData.manager, mode: .add(.de)) {}
        case .managerEditShift:
            PreviewShiftLoader { entry in
                EntryEditorSheet(student: PreviewData.student, manager: PreviewData.manager, mode: .shift(entry)) {}
            }
        case .managerPhotos:
            PreviewShiftLoader { PunchPhotosSheet(studentName: PreviewData.student.name, entry: $0) }
        case .managerAddStudent:
            StudentEditorSheet(manager: PreviewData.manager, mode: .add) { _, _ in }
        case .managerEditStudent:
            StudentEditorSheet(manager: PreviewData.manager, mode: .edit(PreviewData.student)) { _, _ in }
        case .managerExport:
            ExportSheet()
        case .kioskLocked, .kioskPin, .kioskActions, .kioskSuccess, .kioskLockPrompt:
            KioskView()
        }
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

/// Loads yesterday's sample shift, then shows a screen that works on it.
private struct PreviewShiftLoader<Content: View>: View {
    @ViewBuilder let content: (TimeclockStatusEntry) -> Content
    @State private var entry: TimeclockStatusEntry?

    var body: some View {
        Group {
            if let entry {
                content(entry)
            } else {
                ProgressView()
            }
        }
        .task {
            let shifts = (try? await API.fetchTimeclockStatus()) ?? []
            entry = shifts.first { $0.homebaseID == PreviewData.student.homebaseID && $0.clockOut != nil }
        }
    }
}
#endif
