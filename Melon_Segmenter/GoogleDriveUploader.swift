import UIKit
import GoogleSignIn

enum GoogleDriveUploaderError: LocalizedError {
    case invalidServerResponse
    case uploadFailed(statusCode: Int, message: String)
    case notSignedIn
    case sessionExpired

    var errorDescription: String? {
        switch self {
        case .invalidServerResponse:
            return "Invalid response from the upload service."
        case .uploadFailed(let statusCode, let message):
            return "Upload failed (HTTP \(statusCode)): \(message)"
        case .notSignedIn:
            return "Not signed in. Open Settings, sign in with Google, then retry. Your photo is still kept."
        case .sessionExpired:
            return "Your Google session has expired. Open Settings, sign out, then sign in again and retry. Your photo is still kept."
        }
    }
}

/// Sends a capture's artifacts (original photo, segmented cutout, GNG
/// visualization, metrics JSON) plus one CSV row to an Apps Script relay, which
/// writes them into the shared Drive folder. The user's Google ID token
/// identifies the uploader; the app never asks for access to the user's own
/// Drive. See `melon_flutter/apps_script/Code.gs` for the relay.
@MainActor
final class GoogleDriveUploader {
    static let uploadEndpoint = URL(
        string: "https://script.google.com/macros/s/AKfycbz5ZE9W7jSnUAA-6gg5NzSLm3V-vf300kY5Oj-nijOZFHYU8r545xe2nz0BZB_16Z5x/exec"
    )!

    /// `capturedAt` and `hst` describe when the photo was taken (it may be
    /// processed days later), and drive the folder, file names and the
    /// "date"/"hst" values recorded.
    func uploadCaptureBundle(
        captureIndex: String,
        hst: Int,
        capturedAt: Date,
        originalPNGData: Data,
        segmentedPNGData: Data,
        visualizationPNGData: Data,
        metrics: NetDensityMetrics,
        presentingViewController: UIViewController
    ) async throws {
        let payload = try Self.makePayload(
            captureIndex: captureIndex, hst: hst, capturedAt: capturedAt,
            originalPNGData: originalPNGData, segmentedPNGData: segmentedPNGData,
            visualizationPNGData: visualizationPNGData, metrics: metrics
        )

        do {
            try await send(payload, idToken: try await freshIDToken(restore: false))
        } catch GoogleDriveUploaderError.uploadFailed(statusCode: 401, _) {
            // ID tokens last about an hour; renew the session and try once more.
            do {
                try await send(payload, idToken: try await freshIDToken(restore: true))
            } catch GoogleDriveUploaderError.uploadFailed(statusCode: 401, _) {
                throw GoogleDriveUploaderError.sessionExpired
            }
        }
    }

    private func freshIDToken(restore: Bool) async throws -> String {
        var user = GIDSignIn.sharedInstance.currentUser
        if restore || user == nil {
            user = try? await GIDSignIn.sharedInstance.restorePreviousSignIn()
        }
        guard let current = user else { throw GoogleDriveUploaderError.notSignedIn }
        let refreshed = try await current.refreshTokensIfNeeded()
        guard let token = refreshed.idToken?.tokenString else { throw GoogleDriveUploaderError.sessionExpired }
        return token
    }

    private static func makePayload(
        captureIndex: String,
        hst: Int,
        capturedAt: Date,
        originalPNGData: Data,
        segmentedPNGData: Data,
        visualizationPNGData: Data,
        metrics m: NetDensityMetrics
    ) throws -> [String: Any] {
        let index = captureIndex.trimmingCharacters(in: .whitespacesAndNewlines)
        let timestamp = format(capturedAt, "dd_MM_yyyy HH:mm:ss")
        let prefix = "melon-\(index)-HST\(hst)-\(format(capturedAt, "yyyyMMdd'T'HHmmss"))"
        let polarity = m.invertPolarity ? "light" : "dark"

        let metricsJSON: [String: Any] = [
            "captureIndex": index,
            "hst": hst,
            "date": timestamp,
            "uploadedAt": ISO8601DateFormatter().string(from: Date()),
            "polarity": polarity,
            "nodeCount": m.nodeCount,
            "prunedEdgeCount": m.prunedEdgeCount,
            "roiAreaPx": m.roiAreaPx,
            "branchDensity": m.branchDensity,
            "lengthDensity": m.lengthDensity,
            "dataFractionOfROI": m.dataFractionOfROI,
            "strokeWidthPx": m.strokeWidthPx,
            "dEq": m.dEq,
            "meanL": m.meanL,
            "meanA": m.meanA,
            "meanB": m.meanB,
        ]
        let metricsData = try JSONSerialization.data(withJSONObject: metricsJSON, options: [.prettyPrinted])

        func file(_ name: String, _ mime: String, _ data: Data) -> [String: Any] {
            ["name": name, "mime": mime, "dataBase64": data.base64EncodedString()]
        }
        // Same column order as density_log.csv (the relay appends uploader_email).
        let row: [Any] = [
            index, timestamp, polarity, m.nodeCount, m.prunedEdgeCount, m.roiAreaPx, m.branchDensity,
            m.lengthDensity, m.dataFractionOfROI, m.strokeWidthPx, m.dEq, m.meanL, m.meanA, m.meanB, hst,
        ]
        return [
            "dateFolder": format(capturedAt, "dd_MM_yyyy"),
            "files": [
                file("\(prefix)-original.png", "image/png", originalPNGData),
                file("\(prefix)-segmented.png", "image/png", segmentedPNGData),
                file("\(prefix)-gng.png", "image/png", visualizationPNGData),
                file("\(prefix)-metrics.json", "application/json", metricsData),
            ],
            "row": row,
        ]
    }

    private func send(_ payload: [String: Any], idToken: String) async throws {
        var body = payload
        body["idToken"] = idToken

        var request = URLRequest(url: Self.uploadEndpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        request.setValue("text/plain;charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        // Apps Script answers a POST with a redirect to the result; URLSession follows it.
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleDriveUploaderError.invalidServerResponse }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GoogleDriveUploaderError.uploadFailed(
                statusCode: http.statusCode, message: "unexpected response from the upload service.")
        }
        if json["ok"] as? Bool == true { return }
        let message = json["error"] as? String ?? "unknown error"
        throw GoogleDriveUploaderError.uploadFailed(
            statusCode: message.hasPrefix("auth:") ? 401 : http.statusCode, message: message)
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
