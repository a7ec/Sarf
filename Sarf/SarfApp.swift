import SwiftUI
import WebKit
import UIKit

@main
struct SarfApp: App {
    var body: some Scene {
        WindowGroup {
            CalendarScreen()
                .preferredColorScheme(.light)
                .ignoresSafeArea(.container)
        }
    }
}

@MainActor
struct CalendarScreen: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(
            source: "window.__SARF_NATIVE__=true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "ledger")
        let view = WKWebView(frame: .zero, configuration: config)
        view.overrideUserInterfaceStyle = .light
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.backgroundColor = .systemBackground
        view.navigationDelegate = context.coordinator
        context.coordinator.start(view)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "ledger", contentWorld: .page)
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
        weak var browser: WKWebView?
        let page = Bundle.main.url(forResource: "Calendar", withExtension: "html")

        func start(_ view: WKWebView) {
            browser = view
            let center = NotificationCenter.default
            for event in [UIApplication.didBecomeActiveNotification, .sarfChanged, UIApplication.significantTimeChangeNotification] {
                center.addObserver(self, selector: #selector(refresh(_:)), name: event, object: nil)
            }
            loadPage(view)
        }

        func loadPage(_ view: WKWebView) {
            guard let page else { assertionFailure("Missing Calendar.html"); return }
            view.loadFileURL(page, allowingReadAccessTo: page)
        }

        @objc func refresh(_ notification: Notification) {
            browser?.evaluateJavaScript("window.reloadLedger?.()", completionHandler: nil)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadPage(webView) }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let allowed = action.targetFrame?.isMainFrame == true && action.request.url?.isFileURL == true &&
                action.request.url?.standardizedFileURL.path == page?.standardizedFileURL.path
            decisionHandler(allowed ? .allow : .cancel)
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, message.name == "ledger",
                  let origin = message.frameInfo.request.url, origin.isFileURL,
                  origin.standardizedFileURL.path == page?.standardizedFileURL.path,
                  let bytes = try? JSONSerialization.data(withJSONObject: message.body, options: [.fragmentsAllowed]),
                  let request = try? JSONDecoder().decode(LedgerRequest.self, from: bytes)
            else { replyHandler(nil, "Invalid request"); return }
            if request.op == "open" {
                guard let url = URL(string: "shortcuts://") else { replyHandler(nil, "URL"); return }
                UIApplication.shared.open(url, options: [:]) { ok in
                    if ok { replyHandler(true, nil) } else { replyHandler(nil, "Unavailable") }
                }
                return
            }
            Task { @MainActor in
                do {
                    let rows = try await Ledger.shared.apply(request)
                    let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rows))
                    replyHandler(payload, nil)
                } catch { replyHandler(nil, "Ledger operation failed") }
            }
        }
    }
}
