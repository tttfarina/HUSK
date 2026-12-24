import Foundation
import Observation
import UserNotifications
import PlannerCore

/// The reminders of the tasks that have a time. They stay on the phone: nothing goes through a server.
/// The list is written again each time a task changes and each time the app opens.
@Observable
@MainActor
final class ReminderCenter {
    static let never = -1
    private static let leadKey = "reminders.minutesBefore"

    /// Minutes before the start, or `never`.
    private(set) var lead: Int
    /// The person said no in the prompt of iOS, or later in its settings.
    private(set) var isDenied = false
    /// Opens a task whose reminder was touched. A touch that opened the app waits here until the calendar is ready.
    @ObservationIgnored var onOpen: ((UUID) -> Void)? {
        didSet {
            guard let onOpen, let waiting else { return }
            self.waiting = nil
            onOpen(waiting)
        }
    }

    @ObservationIgnored private var waiting: UUID?
    @ObservationIgnored private var tasks: [ReminderTask] = []
    /// What the phone holds. Nil = not known yet: everything is written again.
    @ObservationIgnored private var written: [Reminder]?
    @ObservationIgnored private let taps = ReminderTaps()
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lead = defaults.object(forKey: Self.leadKey) as? Int ?? 0
        taps.onOpen = { [weak self] id in self?.opened(id) }
        // Set at launch, or the touch that opens the app is lost.
        UNUserNotificationCenter.current().delegate = taps
    }

    private func opened(_ id: UUID) {
        if let onOpen { onOpen(id) } else { waiting = id }
    }

    // MARK: Choice and permission

    func choose(_ minutes: Int) {
        lead = minutes
        defaults.set(minutes, forKey: Self.leadKey)
        write()
        askIfNeeded()
    }

    /// The prompt of iOS comes when it makes sense: a task with a time was just added, or the setting was changed.
    func askIfNeeded() {
        guard lead != Self.never else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refresh()
        }
    }

    /// The permission may have changed in the settings of the phone.
    func refresh() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        isDenied = status == .denied
        written = nil
        write()
    }

    // MARK: Writing

    func sync(_ tasks: [ReminderTask]) {
        self.tasks = tasks
        write()
    }

    private func write() {
        let wanted = lead == Self.never ? [] : ReminderPlanner.reminders(
            for: tasks, minutesBefore: lead, now: Date(), calendar: .current)
        guard wanted != written else { return }
        let center = UNUserNotificationCenter.current()
        if let written {
            let kept = Set(wanted.map(\.taskID))
            center.removePendingNotificationRequests(
                withIdentifiers: written.map(\.taskID).filter { !kept.contains($0) }.map(\.uuidString))
        } else {
            center.removeAllPendingNotificationRequests()
        }
        let before = Set((written ?? []).map(\.taskID))
        for reminder in wanted where !before.contains(reminder.taskID) || !(written ?? []).contains(reminder) {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.minutesBefore == 0
                ? L10n.string("reminder.now") : String(localized: "reminder.in \(reminder.minutesBefore)")
            content.sound = .default
            // The same identifier replaces the reminder already there.
            center.add(UNNotificationRequest(
                identifier: reminder.taskID.uuidString, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: reminder.moment, repeats: false)))
        }
        written = wanted
    }
}

/// Receives the touches on the reminders. iOS calls it outside of the main actor.
private final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @MainActor var onOpen: ((UUID) -> Void)?

    /// The app is open: the reminder shows all the same.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = UUID(uuidString: response.notification.request.identifier)
        DispatchQueue.main.async {
            if let id { self.onOpen?(id) }
            completionHandler()
        }
    }
}
