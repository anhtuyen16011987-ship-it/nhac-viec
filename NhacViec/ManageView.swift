import SwiftUI
import UIKit
import WebKit

// MARK: - Tab Quản lý: nhúng app Workforce QC (workforce.html nằm trong gói app)

struct ManageView: View {
    var body: some View {
        ZStack {
            // Cùng màu nền với app quản lý để liền mạch, không tiêu đề, không nền xanh
            Color(red: 0.957, green: 0.969, blue: 0.961).ignoresSafeArea()
            WorkforceWebView()
        }
        .safeAreaInset(edge: .bottom) { BottomBar() }
        // Mở lại tab: vẽ lại để cập nhật ngày hôm nay
        .onAppear { WebHolder.shared.web.evaluateJavaScript("try{render()}catch(e){}", completionHandler: nil) }
    }
}

/// Giữ một WKWebView duy nhất để đổi tab qua lại không bị tải lại, mất màn hình đang xem.
final class WebHolder {
    static let shared = WebHolder()
    let coordinator = WebCoordinator()
    let web: WKWebView

    private init() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        // Báo cho trang web biết đang chạy trong app: ẩn banner phía trên
        cfg.userContentController.addUserScript(WKUserScript(source: "window.__EMBED = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Cầu nối: trang web gửi ảnh (base64) -> app tự copy vào clipboard
        cfg.userContentController.add(coordinator, name: "copyImage")
        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = coordinator
        web.uiDelegate = coordinator
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        if let url = Bundle.main.url(forResource: "workforce", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }
}

struct WorkforceWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { WebHolder.shared.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    var vc = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
    while let p = vc?.presentedViewController { vc = p }
    return vc
}

final class WebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    private var downloadURL: URL?

    // Nhận ảnh PNG (data URL) từ trang web, copy vào clipboard rồi mở Zalo
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "copyImage",
              let str = message.body as? String,
              let comma = str.firstIndex(of: ","),
              let data = Data(base64Encoded: String(str[str.index(after: comma)...])),
              let img = UIImage(data: data) else { return }
        DispatchQueue.main.async {
            UIPasteboard.general.image = img
            WebHolder.shared.web.evaluateJavaScript("toast('Đã copy ảnh, dán vào Zalo')", completionHandler: nil)
            if let url = URL(string: "zalo://") { UIApplication.shared.open(url) }
        }
    }

    // Chặn mở link ngoài trong khung app: zalo://, https://... đều mở bằng ứng dụng tương ứng
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["file", "about", "blob", "data"].contains(scheme) { decisionHandler(.allow); return }
        if navigationAction.targetFrame?.isMainFrame ?? true {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // Xuất file (CSV...) -> mở bảng chia sẻ để lưu / gửi
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: url)
        downloadURL = url
        completionHandler(url)
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloadURL else { return }
        DispatchQueue.main.async {
            let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let top = topViewController() {
                vc.popoverPresentationController?.sourceView = top.view
                vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
                top.present(vc, animated: true)
            }
        }
    }

    // Hộp thoại alert / confirm của trang web
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if let top = topViewController() { top.present(a, animated: true) } else { completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        if let top = topViewController() { top.present(a, animated: true) } else { completionHandler(false) }
    }
}
