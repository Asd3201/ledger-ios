import UIKit
import WebKit

/// 用 WKWebView 承载记账本的本地网页，安卓那套 HTML/JS 直接复用。
final class WebViewController: UIViewController {

    private var webView: WKWebView!

    private let bg = UIColor(red: 0.949, green: 0.957, blue: 0.969, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg

        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []
        conf.websiteDataStore = WKWebsiteDataStore.default()   // 持久化 localStorage
        let ucc = WKUserContentController()
        ucc.add(self, name: "backup")
        ucc.add(self, name: "shareImage")
        conf.userContentController = ucc

        let wv = WKWebView(frame: view.bounds, configuration: conf)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.uiDelegate = self
        wv.navigationDelegate = self
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.allowsBackForwardNavigationGestures = false
        wv.isOpaque = false
        wv.backgroundColor = bg
        wv.scrollView.backgroundColor = bg
        wv.scrollView.bounces = false
        view.addSubview(wv)
        webView = wv

        loadLocalPage()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    private func loadLocalPage() {
        let bundle = Bundle.main
        let url = bundle.url(forResource: "index", withExtension: "html", subdirectory: "www")
            ?? bundle.url(forResource: "index", withExtension: "html")
        guard let fileURL = url else {
            let label = UILabel(frame: view.bounds)
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .darkGray
            label.text = "资源缺失：www/index.html"
            view.addSubview(label)
            return
        }
        webView.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())
    }

    // MARK: - 备份：网页把 JSON 发过来，原生落盘并弹分享面板

    private func exportBackup(_ json: String) {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyyMMdd-HHmm"
        let name = "记账本备份-\(df.string(from: Date())).json"

        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent(name)
        do {
            try json.data(using: .utf8)?.write(to: url, options: .atomic)
            presentShare(url)
        } catch {
            let a = UIAlertController(title: "备份失败", message: error.localizedDescription, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "好", style: .default))
            present(a, animated: true)
        }
    }

    private func presentShare(_ url: URL) {
        let ac = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = ac.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
        }
        present(ac, animated: true)
    }
}

// MARK: - JS -> 原生

extension WebViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        if message.name == "backup", let json = message.body as? String {
            exportBackup(json)
            return
        }
        if message.name == "shareImage", let dict = message.body as? [String: Any],
           let dataUrl = dict["dataUrl"] as? String {
            let name = (dict["filename"] as? String) ?? "记账本.png"
            exportImage(dataUrl: dataUrl, filename: name)
        }
    }

    /// 网页画布导出的 PNG（base64）→ 临时文件 → 系统分享面板（可选微信）
    private func exportImage(dataUrl: String, filename: String) {
        var b64 = dataUrl
        if let range = b64.range(of: "base64,") {
            b64 = String(b64[range.upperBound...])
        }
        guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
              let image = UIImage(data: data) else {
            let a = UIAlertController(title: "出图失败", message: "图片数据无法解析", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "好", style: .default))
            present(a, animated: true)
            return
        }
        let safeName = filename.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        do {
            try data.write(to: url, options: .atomic)
            _ = image
            presentShare(url)
        } catch {
            let a = UIAlertController(title: "保存失败", message: error.localizedDescription, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "好", style: .default))
            present(a, animated: true)
        }
    }
}

// MARK: - alert / confirm / prompt（WKWebView 必须自己实现，否则网页弹窗不显示）

extension WebViewController: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "好", style: .default) { _ in
            completionHandler(a.textFields?.first?.text)
        })
        present(a, animated: true)
    }
}

// MARK: - 只允许本地页面，外链交给系统浏览器

extension WebViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if url.isFileURL || url.scheme == "about" {
            decisionHandler(.allow)
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        decisionHandler(.cancel)
    }
}