import Foundation
import StarboardKit
import UserNotifications

@MainActor
final class ReviewNotifier: NSObject, UNUserNotificationCenterDelegate {
    var onOpenReview: ((AppID, ReviewID) -> Void)?

    func configure() {
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    func post(reviews: [Review], appName: (AppID) -> String, lowRatingsOnly: Bool) async {
        let selected = reviews.filter { review in
            !lowRatingsOnly || review.rating <= 3
        }
        for review in selected.prefix(5) {
            let content = UNMutableNotificationContent()
            content.title = appName(review.appID)
            content.body = "\(review.rating)★ \(review.title)"
            content.userInfo = [
                "appID": review.appID.rawValue,
                "reviewID": review.id.rawValue,
            ]
            let request = UNNotificationRequest(
                identifier: "review-\(review.appID.rawValue)-\(review.id.rawValue)",
                content: content,
                trigger: nil
            )
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let app = info["appID"] as? String, let review = info["reviewID"] as? String else { return }
        await MainActor.run {
            onOpenReview?(AppID(app), ReviewID(review))
        }
    }
}
