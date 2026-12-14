import SwiftUI
import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

struct LedgerWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.setURLSchemeHandler(LedgerSchemeHandler(), forURLScheme: LedgerSchemeHandler.scheme)

        let contentController = WKUserContentController()
        let coordinator = context.coordinator
        contentController.add(WeakScriptMessageHandler(coordinator), name: "ledgerStorage")
        contentController.add(WeakScriptMessageHandler(coordinator), name: "ledgerOTA")

        let bootstrapScript = WKUserScript(
            source: Self.makeBootstrapScript(),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        contentController.addUserScript(bootstrapScript)

        let polishScript = WKUserScript(
            source: "document.documentElement.style.webkitTouchCallout='none'; document.documentElement.style.webkitTextSizeAdjust='100%';",
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        contentController.addUserScript(polishScript)
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.uiDelegate = coordinator
        webView.navigationDelegate = coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0, alpha: 1.0)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.alwaysBounceVertical = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.isDirectionalLockEnabled = true
        webView.scrollView.contentInset = .zero
        webView.scrollView.verticalScrollIndicatorInsets = .zero
        webView.allowsBackForwardNavigationGestures = false
        webView.isMultipleTouchEnabled = true

        coordinator.attach(webView: webView)
        coordinator.loadApp()
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    @MainActor
    static func makeBootstrapScript() -> String {
        let ota = OTAUpdateManager.shared
        let storedJSON = LedgerStorageStore.shared.loadJSON()
        var payload: [String: Any] = [
            "appVersion": ota.appVersion,
            "webVersion": ota.effectiveWebVersion,
            "isOTA": ota.isRunningOTA
        ]
        if let storedJSON {
            payload["initialData"] = storedJSON
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            return "window.__LEDGER_NATIVE__ = {};"
        }
        return "window.__LEDGER_NATIVE__ = \(json);"
    }

    @MainActor
    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
        private weak var webView: WKWebView?

        func attach(webView: WKWebView) {
            self.webView = webView
            let ota = OTAUpdateManager.shared
            ota.onEvent = { [weak self] event in
                self?.forwardOTAEvent(event)
            }
            ota.onReloadRequired = { [weak self] in
                self?.reloadWithUpdatedBootstrap()
            }
        }

        func loadApp() {
            guard let webView else { return }
            OTAUpdateManager.shared.startBootWatchdogIfNeeded()
            let request = URLRequest(
                url: LedgerSchemeHandler.entryURL,
                cachePolicy: .reloadIgnoringLocalAndRemoteCacheData
            )
            webView.load(request)
        }

        private func reloadWithUpdatedBootstrap() {
            guard let webView else { return }
            let controller = webView.configuration.userContentController
            controller.removeAllUserScripts()
            controller.addUserScript(WKUserScript(
                source: LedgerWebView.makeBootstrapScript(),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
            controller.addUserScript(WKUserScript(
                source: "document.documentElement.style.webkitTouchCallout='none'; document.documentElement.style.webkitTextSizeAdjust='100%';",
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            ))
            loadApp()
        }

        private func forwardOTAEvent(_ event: OTAEvent) {
            guard let webView else { return }
            var dict: [String: Any]
            switch event {
            case .checking:
                dict = ["type": "checking"]
            case .upToDate(let version):
                dict = ["type": "upToDate", "version": version]
            case .updateReady(let version, let notes):
                dict = ["type": "updateReady", "version": version, "notes": notes ?? ""]
            case .nativeUpdateRequired(let minAppVersion, let releaseUrl):
                dict = ["type": "nativeUpdateRequired", "minAppVersion": minAppVersion, "releaseUrl": releaseUrl ?? ""]
            case .rolledBack(let failedVersion, let activeVersion):
                dict = ["type": "rolledBack", "failedVersion": failedVersion, "activeVersion": activeVersion]
            case .failed(let message):
                dict = ["type": "failed", "message": message]
            }
            guard let data = try? JSONSerialization.data(withJSONObject: dict),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.__ledgerOTAEvent && window.__ledgerOTAEvent(\(json));")
        }

        // MARK: - WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }

            if message.name == "ledgerStorage" {
                if body["action"] as? String == "save", let payload = body["payload"] as? String {
                    LedgerStorageStore.shared.saveJSON(payload)
                }
                return
            }

            if message.name == "ledgerOTA" {
                let type = body["type"] as? String ?? ""
                switch type {
                case "ready":
                    OTAUpdateManager.shared.markBootSucceeded()
                    OTAUpdateManager.shared.checkForUpdates(manual: false)
                case "bootError":
                    let reason = body["message"] as? String ?? "JS boot error"
                    if OTAUpdateManager.shared.needsBootVerification {
                        OTAUpdateManager.shared.rollbackPendingVersion(reason: reason)
                    }
                case "checkUpdate":
                    OTAUpdateManager.shared.checkForUpdates(manual: true)
                case "applyUpdate":
                    OTAUpdateManager.shared.applyStagedUpdate()
                case "openURL":
                    if let raw = body["url"] as? String,
                       let url = URL(string: raw),
                       url.scheme == "https" {
                        UIApplication.shared.open(url)
                    }
                default:
                    break
                }
            }
        }

        // MARK: - WKNavigationDelegate

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if url.scheme == LedgerSchemeHandler.scheme || url.isFileURL || url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if OTAUpdateManager.shared.needsBootVerification {
                OTAUpdateManager.shared.rollbackPendingVersion(reason: error.localizedDescription)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if OTAUpdateManager.shared.needsBootVerification {
                OTAUpdateManager.shared.rollbackPendingVersion(reason: "WebContent process terminated")
            } else {
                loadApp()
            }
        }

        // MARK: - WKUIDelegate

        private func topViewController(from webView: WKWebView) -> UIViewController? {
            let root = webView.window?.rootViewController
                ?? UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .flatMap(\.windows)
                    .first(where: \.isKeyWindow)?
                    .rootViewController

            var current = root
            while let presented = current?.presentedViewController {
                current = presented
            }
            return current
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let presenter = topViewController(from: webView) else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.overrideUserInterfaceStyle = .dark
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler()
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let presenter = topViewController(from: webView) else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.overrideUserInterfaceStyle = .dark
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
                completionHandler(false)
            })
            let isDestructive = message.lowercased().contains("удалить")
            alert.addAction(UIAlertAction(
                title: isDestructive ? "Удалить" : "ОК",
                style: isDestructive ? .destructive : .default
            ) { _ in
                completionHandler(true)
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            guard let presenter = topViewController(from: webView) else {
                completionHandler(nil)
                return
            }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.overrideUserInterfaceStyle = .dark
            alert.addTextField { textField in
                textField.text = defaultText
                textField.keyboardAppearance = .dark
                if prompt.lowercased().contains("сколько") || prompt.lowercased().contains("сумм") {
                    textField.keyboardType = .decimalPad
                    textField.placeholder = "0"
                }
            }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
                completionHandler(nil)
            })
            alert.addAction(UIAlertAction(title: "Добавить", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            presenter.present(alert, animated: true)
        }
    }
}
