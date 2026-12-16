import SwiftUI
import WebKit

// WebKit streams the browser's local recording to a temporary file without a server upload.
struct StationBrowser: UIViewRepresentable {
    // Reuse the private-site login when a QR expires during sign-in. Everything is in memory.
    @MainActor private static var session: WKWebsiteDataStore?
    @MainActor static var accountSession: WKWebsiteDataStore {
        if let session { return session }
        let fresh = WKWebsiteDataStore.nonPersistent()
        session = fresh
        return fresh
    }
    @MainActor static func clearSession() { session = nil }
    let invitation: URL
    let received: (URL) -> Void
    let problem: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(received: received, problem: problem) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.accountSession
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let label = """
        if (location.origin === 'https://\(StationInvitation.host)') {
          const label = () => {
            const button = document.getElementById('camera-download');
            if (button && button.textContent !== '保存到健身日历') button.textContent = '保存到健身日历';
          };
          new MutationObserver(label).observe(document.body, {childList:true,subtree:true});
          label();
        }
        """
        configuration.userContentController.addUserScript(WKUserScript(source: label,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.load(URLRequest(url: invitation))
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        view.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate {
        let received: (URL) -> Void
        let problem: (String) -> Void
        private var active: WKDownload?
        private var destination: URL?
        init(received: @escaping (URL) -> Void, problem: @escaping (String) -> Void) {
            self.received = received
            self.problem = problem
        }
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
            // The iPhone receives remote video in this view. Local capture belongs to the phone-tripod flow.
            decisionHandler(.deny)
            problem("请退出取景，重新扫描拍摄设备的连接码。使用 iPhone 摄像头时请选择「手机三脚架」。")
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = navigationAction.request.url
            if navigationAction.shouldPerformDownload || url?.scheme == "blob" {
                let origin = navigationAction.sourceFrame.securityOrigin
                let allowed = active == nil && navigationAction.sourceFrame.isMainFrame &&
                    origin.protocol == "https" && origin.host == StationInvitation.host &&
                    url?.absoluteString.hasPrefix("blob:https://" + StationInvitation.host + "/") == true
                decisionHandler(allowed ? .download : .cancel)
                return
            }
            decisionHandler(url?.scheme == "https" || url?.absoluteString == "about:blank" ? .allow : .cancel)
        }
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            guard active == nil else { download.cancel { _ in }; return }
            active = download
            download.delegate = self
        }
        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            guard download === active else { completionHandler(nil); return }
            let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
            destination = file
            completionHandler(file)
        }
        func downloadDidFinish(_ download: WKDownload) {
            guard active === download, let url = destination else { return }
            active = nil
            destination = nil
            received(url)
        }
        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            guard download === active else { return }
            clear()
            problem("录像传输中断。可在工位页面重试保存，或从浏览器下载后导入。")
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { problem("工位页面未能打开。请检查网络或用 Safari 打开连接。") }
        }
        static let disconnected = "工位画面已断开。请点「退出工位」，再扫描设备上的新二维码。"

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // An invitation is one-use. Never replay it or reopen a live camera
            // after a process exit. Let the trainee claim a fresh code instead.
            stop()
            problem(Self.disconnected)
        }
        func stop() {
            active?.cancel { _ in }
            clear()
        }
        private func clear() {
            active = nil
            if let destination { try? FileManager.default.removeItem(at: destination) }
            destination = nil
        }
    }
}
