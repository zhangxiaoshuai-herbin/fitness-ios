import SwiftUI
import WebKit

struct CommunityDraft {
    let post: Post
    let photoURL: URL?

    func payload() async throws -> [String: Any] {
        var data: [String: Any] = [
            "id": post.id.uuidString.lowercased(),
            "body": post.text,
            "workout": post.workout.map { $0.name + " · " + $0.summary } ?? ""
        ]
        if let photoURL {
            let encoded = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: photoURL).base64EncodedString()
            }.value
            data["jpeg"] = encoded
        }
        return data
    }
}

struct CommunityBrowser: UIViewRepresentable {
    let draft: CommunityDraft?
    let manageData: Bool
    let onError: (String) -> Void

    static func acceptsDraftMessage(scheme: String, host: String, port: Int, mainFrame: Bool, path: String?) -> Bool {
        mainFrame && scheme == "https" && host == StationInvitation.host &&
            (port == 0 || port == 443) && (path == "/" || path == "/index.html")
    }

    func makeCoordinator() -> Coordinator { Coordinator(draft: draft, onError: onError) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = StationBrowser.accountSession
        let content = config.userContentController
        content.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "communityDraft")
        let surface = manageData ? "privacy" : (draft == nil ? "feed" : "draft")
        let initialPage = manageData ? "#community-data" : "#feed"
        let bootstrap = """
        if (location.origin === 'https://\(StationInvitation.host)' && ['/', '/index.html'].includes(location.pathname)) {
          window.fitnessCommunitySurface = '\(surface)';
          const mark = () => { document.documentElement.dataset.fitnessCommunity = window.fitnessCommunitySurface; };
          if (document.documentElement) mark(); else document.addEventListener('DOMContentLoaded', mark, {once:true});
          if (location.hash !== '\(initialPage)' && (window.fitnessCommunitySurface !== 'feed' || location.hash !== '#community-data')) {
            location.replace('\(initialPage)');
          }
        }
        """
        content.addUserScript(WKUserScript(source: bootstrap, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: URL(string: "https://\(StationInvitation.host)/\(initialPage)")!))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "communityDraft", contentWorld: .page)
        view.navigationDelegate = nil
        view.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
        let draft: CommunityDraft?
        let onError: (String) -> Void
        init(draft: CommunityDraft?, onError: @escaping (String) -> Void) {
            self.draft = draft
            self.onError = onError
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            let frame = message.frameInfo, origin = frame.securityOrigin
            guard let draft, message.body as? String == "prepare",
                  CommunityBrowser.acceptsDraftMessage(scheme: origin.protocol, host: origin.host,
                      port: origin.port, mainFrame: frame.isMainFrame, path: frame.request.url?.path)
            else { replyHandler(nil, "无法读取这条本机手记。"); return }
            Task {
                do { replyHandler(try await draft.payload(), nil) }
                catch { replyHandler(nil, "照片读取失败，请返回本机手记后重试。") }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = navigationAction.request.url
            decisionHandler(url?.scheme == "https" || url?.absoluteString == "about:blank" ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onError("社区连接中断，请检查网络后重试。") }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onError("社区页面未能加载。") }
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onError("社区页面已退出，请重新连接。") }
    }
}

struct CommunityTimeline: View {
    var draft: CommunityDraft?
    var manageData = false
    @State private var error: String?
    @State private var attempt = 0
    var body: some View {
        Group {
            if let error {
                ContentUnavailableView {
                    Label("暂时无法打开社区", systemImage: "wifi.slash")
                } description: { Text(error) } actions: {
                    Button("重新连接") { self.error = nil; attempt += 1 }
                }
            } else {
                CommunityBrowser(draft: draft, manageData: manageData) { error = $0 }.id(attempt)
            }
        }
        .background(Ink.background)
    }
}
