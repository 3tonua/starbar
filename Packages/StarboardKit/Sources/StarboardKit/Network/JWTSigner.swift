import CryptoKit
import Foundation

enum JWTSigner {
    static func token(credentials: APICredentials, now: Date, lifetime: TimeInterval = 15 * 60) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let header = JWTHeader(alg: "ES256", kid: credentials.keyID, typ: "JWT")
        let issuedAt = Int(now.timeIntervalSince1970)
        let expiresAt = Int(now.addingTimeInterval(lifetime).timeIntervalSince1970)
        let payloadData: Data
        if credentials.isIndividual {
            payloadData = try encoder.encode(
                IndividualPayload(sub: "user", iat: issuedAt, exp: expiresAt, aud: "appstoreconnect-v1")
            )
        } else {
            guard let issuer = credentials.issuerID, !issuer.isEmpty else {
                throw StarboardError.unauthorized
            }
            payloadData = try encoder.encode(
                TeamPayload(iss: issuer, iat: issuedAt, exp: expiresAt, aud: "appstoreconnect-v1")
            )
        }

        let headerPart = base64URL(try encoder.encode(header))
        let payloadPart = base64URL(payloadData)
        let signingInput = Data("\(headerPart).\(payloadPart)".utf8)
        let key = try P256.Signing.PrivateKey(pemRepresentation: credentials.privateKeyPEM)
        let signature = try key.signature(for: signingInput)
        return "\(headerPart).\(payloadPart).\(base64URL(signature.rawRepresentation))"
    }

    private struct JWTHeader: Encodable {
        var alg: String
        var kid: String
        var typ: String
    }

    private struct TeamPayload: Encodable {
        var iss: String
        var iat: Int
        var exp: Int
        var aud: String
    }

    private struct IndividualPayload: Encodable {
        var sub: String
        var iat: Int
        var exp: Int
        var aud: String
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

actor TokenCache {
    private var token: String?
    private var expiresAt: Date?

    func currentToken(credentials: APICredentials, clock: any Clock) throws -> String {
        if let token, let expiresAt, expiresAt.timeIntervalSince(clock.now) > 60 {
            return token
        }
        let fresh = try JWTSigner.token(credentials: credentials, now: clock.now)
        token = fresh
        expiresAt = clock.now.addingTimeInterval(15 * 60)
        return fresh
    }

    func invalidate() {
        token = nil
        expiresAt = nil
    }
}
