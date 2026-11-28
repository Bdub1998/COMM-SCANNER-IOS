import Foundation
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
final class WebSessionBridge: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var _webView: WKWebView?
    private weak var store: ScannerStore?
    private let homeURL = URL(string: "https://andalusiascanner.com/")!
    private let callsURL = URL(string: "https://andalusiascanner.com/calls")!
    private let cookieArchiveKey = "commScannerSavedCookiesV1"
    private var didWarmUp = false

    @Published var isLoadingPage: Bool = false

    init(store: ScannerStore) {
        self.store = store
        super.init()
        restorePersistedCookiesToSharedStorage()
    }

    var webView: WKWebView {
        if let existing = _webView {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let userContentController = WKUserContentController()
        let script = WKUserScript(
            source: Self.bridgeJavaScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        userContentController.addUserScript(script)
        userContentController.add(WeakScriptMessageHandler(delegate: self), name: "scannerBridge")
        config.userContentController = userContentController

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        _webView = wv
        return wv
    }

    /// Called automatically when the dashboard opens so returning users stay logged in without opening the login sheet.
    func warmSessionAndLoadFeed() {
        guard !didWarmUp else { return }
        didWarmUp = true

        let savedCookies = loadPersistedCookies()
        let wv = webView
        let cookieStore = wv.configuration.websiteDataStore.httpCookieStore

        if savedCookies.isEmpty {
            wv.load(URLRequest(url: callsURL))
            store?.startBackgroundPollingIfAvailable()
            return
        }

        let group = DispatchGroup()
        for cookie in savedCookies {
            HTTPCookieStorage.shared.setCookie(cookie)
            group.enter()
            cookieStore.setCookie(cookie) {
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.webView.load(URLRequest(url: self.callsURL))
            self.store?.startBackgroundPollingIfAvailable()
        }
    }

    func loadFeed() {
        webView.load(URLRequest(url: callsURL))
    }

    func loadLoginPage() {
        webView.load(URLRequest(url: homeURL))
    }

    func syncCookies() {
        guard let wv = _webView else { return }
        wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }
            let storage = HTTPCookieStorage.shared
            var siteCookies: [HTTPCookie] = []
            var hasSessionCookie = false

            for cookie in cookies {
                storage.setCookie(cookie)
                if cookie.domain.contains("andalusiascanner") {
                    siteCookies.append(cookie)
                    let name = cookie.name.lowercased()
                    if name.contains("session") || name.contains("auth") || name.contains("token") || name.contains("user") || name.contains("sb-") || name.contains("jwt") {
                        hasSessionCookie = true
                    }
                }
            }

            if !siteCookies.isEmpty {
                self.persistCookies(siteCookies)
            }

            Task { @MainActor in
                if hasSessionCookie {
                    self.store?.isLoggedIn = true
                }
            }
        }
    }

    private func persistCookies(_ cookies: [HTTPCookie]) {
        let props: [[String: Any]] = cookies.compactMap { cookie in
            guard let raw = cookie.properties else { return nil }
            var dict: [String: Any] = [:]
            for (k, v) in raw {
                if v is String || v is NSNumber || v is Date {
                    dict[k.rawValue] = v
                }
            }
            return dict
        }
        UserDefaults.standard.set(props, forKey: cookieArchiveKey)
    }

    private func loadPersistedCookies() -> [HTTPCookie] {
        guard let saved = UserDefaults.standard.array(forKey: cookieArchiveKey) as? [[String: Any]] else {
            return []
        }
        return saved.compactMap { raw in
            var props: [HTTPCookiePropertyKey: Any] = [:]
            for (k, v) in raw {
                props[HTTPCookiePropertyKey(k)] = v
            }
            return HTTPCookie(properties: props)
        }
    }

    private func restorePersistedCookiesToSharedStorage() {
        for cookie in loadPersistedCookies() {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoadingPage = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoadingPage = false
        syncCookies()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoadingPage = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoadingPage = false
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "scannerBridge",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        syncCookies()

        switch type {
        case "jsonPayload":
            guard let urlString = body["url"] as? String,
                  let text = body["payload"] as? String,
                  let data = text.data(using: .utf8),
                  let sourceURL = URL(string: urlString, relativeTo: callsURL)?.absoluteURL else { return }

            let parsed = CallPayloadParser.parseJSONData(data, baseURL: sourceURL)
            if !parsed.isEmpty {
                store?.isLoggedIn = true
                if store?.detectedCallsEndpoint == nil && sourceURL.absoluteString.lowercased().contains("call") {
                    store?.detectedCallsEndpoint = sourceURL.absoluteString
                    store?.startBackgroundPollingIfAvailable()
                }
                let isInitial = store?.calls.isEmpty ?? true
                store?.ingestCalls(parsed, isInitialBatch: isInitial)
            }

        case "audioEvent":
            guard let src = body["src"] as? String,
                  let audioURL = URL(string: src, relativeTo: callsURL)?.absoluteURL else { return }

            let call = ScannerCall(
                id: audioURL.absoluteString,
                audioURL: audioURL,
                agency: (body["agency"] as? String) ?? "",
                county: (body["county"] as? String) ?? "",
                summary: (body["summary"] as? String) ?? "",
                transcript: (body["transcript"] as? String) ?? "",
                timestamp: Date(),
                duration: nil
            )
            store?.isLoggedIn = true
            store?.ingestCalls([call], isInitialBatch: false)

        default:
            break
        }
    }

    private static let bridgeJavaScript = """
    (function() {
        if (window.__commScannerBridgeInstalled) return;
        window.__commScannerBridgeInstalled = true;

        function post(msg) {
            try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scannerBridge) {
                    window.webkit.messageHandlers.scannerBridge.postMessage(msg);
                }
            } catch (e) {}
        }

        const origFetch = window.fetch;
        if (origFetch) {
            window.fetch = async function(...args) {
                const response = await origFetch.apply(this, args);
                try {
                    const url = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || '';
                    const contentType = response.headers.get('content-type') || '';
                    if (contentType.includes('application/json')) {
                        const clone = response.clone();
                        clone.text().then(text => {
                            if (text && (text.includes('audio') || text.includes('transcript') || text.includes('mp3') || text.includes('summary'))) {
                                post({ type: 'jsonPayload', url: url, payload: text });
                            }
                        }).catch(() => {});
                    }
                } catch (e) {}
                return response;
            };
        }

        const origPlay = HTMLMediaElement.prototype.play;
        if (origPlay) {
            HTMLMediaElement.prototype.play = function() {
                try {
                    if (this.src) {
                        post({ type: 'audioEvent', src: this.src });
                        this.muted = true;
                    }
                } catch (e) {}
                return origPlay.apply(this, arguments);
            };
        }
    })();
    """
}
