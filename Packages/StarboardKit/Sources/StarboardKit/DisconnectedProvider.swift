import Foundation

/// Live mode before the user connects App Store Connect.
public struct DisconnectedProvider: DataProvider {
    public init() {}

    public func fetchSnapshot() async throws -> Snapshot {
        throw StarboardError.disconnected
    }
}
