import Foundation
import Combine

@MainActor
final class ScannerStore: ObservableObject {
    @Published var calls: [ScannerCall] = []
    @Published var selectedCounty: CountyFilter {
        didSet { UserDefaults.standard.set(selectedCounty.rawValue, forKey: "selectedCounty") }
    }
    @Published var selectedAgency: AgencyFilter {
        didSet { UserDefaults.standard.set(selectedAgency.rawValue, forKey: "selectedAgency") }
    }
    @Published var searchText: String = ""
    @Published var isLoggedIn: Bool {
        didSet { UserDefaults.standard.set(isLoggedIn, forKey: "persistedIsLoggedIn") }
    }
    @Published var detectedCallsEndpoint: String? {
        didSet {
            if let ep = detectedCallsEndpoint {
                UserDefaults.standard.set(ep, forKey: "persistedCallsEndpoint")
            }
        }
    }
    @Published var lastSyncDate: Date? = nil

    let audioManager: AudioPlayerManager
    private var seenCallIDs: Set<String> = []
    private var pollTimer: Timer?

    init(audioManager: AudioPlayerManager) {
        self.audioManager = audioManager
        let savedCounty = UserDefaults.standard.string(forKey: "selectedCounty") ?? ""
        let savedAgency = UserDefaults.standard.string(forKey: "selectedAgency") ?? ""
        self.selectedCounty = CountyFilter(rawValue: savedCounty) ?? .all
        self.selectedAgency = AgencyFilter(rawValue: savedAgency) ?? .all
        self.isLoggedIn = UserDefaults.standard.bool(forKey: "persistedIsLoggedIn")
        self.detectedCallsEndpoint = UserDefaults.standard.string(forKey: "persistedCallsEndpoint")
    }

    var filteredCalls: [ScannerCall] {
        calls.filter { call in
            guard call.matches(county: selectedCounty, agency: selectedAgency) else { return false }
            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return true
            }
            let q = searchText.lowercased()
            return call.displayAgency.lowercased().contains(q)
                || call.displaySummary.lowercased().contains(q)
                || call.transcript.lowercased().contains(q)
                || call.county.lowercased().contains(q)
        }
    }

    func ingestCalls(_ incoming: [ScannerCall], isInitialBatch: Bool) {
        guard !incoming.isEmpty else { return }
        lastSyncDate = Date()

        var newlyAdded: [ScannerCall] = []
        for call in incoming {
            if seenCallIDs.contains(call.id) {
                if let idx = calls.firstIndex(where: { $0.id == call.id }) {
                    if call.transcript.count > calls[idx].transcript.count || call.summary.count > calls[idx].summary.count {
                        calls[idx] = call
                    }
                }
                continue
            }
            seenCallIDs.insert(call.id)
            calls.append(call)
            newlyAdded.append(call)
        }

        calls.sort { $0.timestamp > $1.timestamp }
        if calls.count > 250 {
            calls = Array(calls.prefix(250))
        }

        if !isInitialBatch && audioManager.isLiveMonitoring {
            for call in newlyAdded.reversed() where call.matches(county: selectedCounty, agency: selectedAgency) {
                audioManager.enqueueLiveCall(call)
            }
        }
    }

    func startBackgroundPollingIfAvailable() {
        pollTimer?.invalidate()
        guard let endpoint = detectedCallsEndpoint, let url = URL(string: endpoint) else { return }
        Task { await pollEndpoint(url) }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.pollEndpoint(url)
            }
        }
    }

    func stopBackgroundPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollEndpoint(_ url: URL) async {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        if let cookies = HTTPCookieStorage.shared.cookies(for: url) {
            let headers = HTTPCookie.requestHeaderFields(with: cookies)
            for (k, v) in headers {
                request.setValue(v, forHTTPHeaderField: k)
            }
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
            let parsed = CallPayloadParser.parseJSONData(data, baseURL: url)
            if !parsed.isEmpty {
                isLoggedIn = true
                ingestCalls(parsed, isInitialBatch: calls.isEmpty)
            }
        } catch {
            // Silently retry on next interval
        }
    }
}

enum CallPayloadParser {
    static func parseJSONData(_ data: Data, baseURL: URL) -> [ScannerCall] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var items: [[String: Any]] = []

        if let array = json as? [[String: Any]] {
            items = array
        } else if let dict = json as? [String: Any] {
            for key in ["calls", "data", "items", "results", "feed"] {
                if let nested = dict[key] as? [[String: Any]] {
                    items = nested
                    break
                }
            }
            if items.isEmpty && extractAudioURL(from: dict, baseURL: baseURL) != nil {
                items = [dict]
            }
        }

        return items.compactMap { parseDictionary($0, baseURL: baseURL) }
    }

    static func parseDictionary(_ dict: [String: Any], baseURL: URL) -> ScannerCall? {
        guard let audioURL = extractAudioURL(from: dict, baseURL: baseURL) else { return nil }

        let id = stringValue(dict, keys: ["id", "call_id", "callId", "uuid"]) ?? audioURL.absoluteString
        let agency = stringValue(dict, keys: ["agency", "department", "talkgroup", "talkgroup_name", "channel", "unit", "service"]) ?? ""
        let county = stringValue(dict, keys: ["county", "location", "area", "jurisdiction"]) ?? ""
        let summary = stringValue(dict, keys: ["summary", "title", "description", "headline", "short_summary"]) ?? ""
        let transcript = stringValue(dict, keys: ["transcript", "full_transcript", "text", "transcription", "body"]) ?? ""
        let timestamp = dateValue(dict, keys: ["timestamp", "created_at", "createdAt", "time", "date", "start_time"]) ?? Date()
        let duration = doubleValue(dict, keys: ["duration", "length", "seconds"])

        return ScannerCall(
            id: id,
            audioURL: audioURL,
            agency: agency,
            county: county,
            summary: summary,
            transcript: transcript,
            timestamp: timestamp,
            duration: duration
        )
    }

    private static func extractAudioURL(from dict: [String: Any], baseURL: URL) -> URL? {
        let keys = ["audio_url", "audioUrl", "audio", "mp3", "mp3_url", "stream_url", "recording_url", "file_url", "src", "url"]
        for key in keys {
            if let raw = dict[key] as? String, !raw.isEmpty {
                let lower = raw.lowercased()
                if key == "url" && !(lower.contains("audio") || lower.contains(".mp3") || lower.contains(".m4a") || lower.contains(".wav") || lower.contains(".ogg") || lower.contains("stream") || lower.contains("call")) {
                    continue
                }
                if let resolved = URL(string: raw, relativeTo: baseURL)?.absoluteURL {
                    return resolved
                }
            }
        }
        return nil
    }

    private static func stringValue(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let s = dict[key] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return s.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let n = dict[key] as? NSNumber {
                return n.stringValue
            }
        }
        return nil
    }

    private static func doubleValue(_ dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let d = dict[key] as? Double { return d }
            if let i = dict[key] as? Int { return Double(i) }
            if let s = dict[key] as? String, let d = Double(s) { return d }
        }
        return nil
    }

    private static func dateValue(_ dict: [String: Any], keys: [String]) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()

        for key in keys {
            if let s = dict[key] as? String {
                if let d = iso.date(from: s) ?? isoBasic.date(from: s) { return d }
            }
            if let ts = dict[key] as? Double {
                return ts > 1_000_000_000_000 ? Date(timeIntervalSince1970: ts / 1000.0) : Date(timeIntervalSince1970: ts)
            }
            if let ts = dict[key] as? Int {
                return ts > 1_000_000_000_000 ? Date(timeIntervalSince1970: Double(ts) / 1000.0) : Date(timeIntervalSince1970: Double(ts))
            }
        }
        return nil
    }
}
