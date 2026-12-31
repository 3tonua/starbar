import Foundation

/// Summary Sales Report product type identifiers from Apple's reporting reference.
public enum ProductKind: String, Sendable {
    case firstTimeDownload
    case redownload
    case update
    case inAppPurchase
    case restoredPurchase
    case unknown
}

public enum ProductType {
    public static func kind(for identifier: String) -> ProductKind {
        switch identifier {
        case "1", "1F", "1T", "1E", "1EP", "1EU", "F1", "1-B", "F1-B":
            .firstTimeDownload
        case "3", "3F":
            .redownload
        case "7", "7F", "7T", "F7":
            .update
        case "IA1", "IA1-M", "IA9", "IA9-M", "IAY", "IAY-M", "FI1":
            .inAppPurchase
        case "IA3":
            .restoredPurchase
        default:
            .unknown
        }
    }
}
