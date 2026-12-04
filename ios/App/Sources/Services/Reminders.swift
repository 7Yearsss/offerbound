import Foundation
import UserNotifications
import OfferboundCore

/// One reminder a day at the chosen time, written from the plan: what's up next and how long is left.
/// Rescheduled whenever the app goes to the background or an answer is saved, so a day already
/// practised gets no nudge and the text is never stale.
@MainActor
enum Reminders {
    static let enabledKey = "pref.reminders"
    static let timeKey = "pref.reminderTime" // minutes after midnight
    private static let prefix = "daily-"
    private static let horizon = 7

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var minutes: Int { UserDefaults.standard.object(forKey: timeKey) as? Int ?? 19 * 60 }

    /// Asks once; returns whether reminders can be shown.
    static func requestPermission() async -> Bool {
        // Prompts only the first time; afterwards it answers with the current setting.
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(model: AppModel, now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<horizon).map { prefix + "\($0)" })
        guard isEnabled, let snapshot = model.today else { return }

        let calendar = Calendar.current
        let streak = model.log.streak(now: now)
        let practisedToday = model.log.practisedToday(now: now)
        for offset in 0..<horizon {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let fire = calendar.date(byAdding: .minute, value: minutes, to: day),
                  fire > now else { continue }
            if offset == 0 && practisedToday { continue }
            let daysLeft = snapshot.readiness.daysLeft.map { $0 - offset }
            if let daysLeft, daysLeft < 0 { break }

            let content = UNMutableNotificationContent()
            content.sound = .default
            content.threadIdentifier = "daily"
            if offset == 0, let next = snapshot.upNext {
                content.title = next.isWeak ? "\(next.title) needs another go" : next.title
                content.body = [
                    "\(snapshot.remaining.count) on today's plan",
                    daysLeft.map { $0 == 0 ? "interview today" : "\($0) days to go" },
                ].compactMap { $0 }.joined(separator: " · ")
            } else if daysLeft == 0 {
                content.title = "Interview day"
                content.body = "Two minutes out loud to warm up."
            } else if offset == 0 && streak > 0 {
                content.title = "Keep the \(streak)-day streak"
                content.body = daysLeft.map { "\($0) days to go · readiness \(snapshot.readiness.current)" } ?? "Readiness \(snapshot.readiness.current)"
            } else {
                content.title = "A few minutes out loud"
                content.body = daysLeft.map { "\($0) days to go" } ?? "Today's plan is ready"
            }

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let request = UNNotificationRequest(identifier: prefix + "\(offset)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            try? await center.add(request)
        }
    }
}
