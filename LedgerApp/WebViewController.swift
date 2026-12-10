import UIKit
import WebKit

/// 用 WKWebView 承载记账本的本地网页，安卓那套 HTML/JS 直接复用。
final class WebViewController: UIViewController {

    private var webView: WKWebView!
    private let photoBridge = PhotoBridge()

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
        ucc.addScriptMessageHandler(photoBridge, contentWorld: .page, name: "fs")   // 票据原图读写（带返回值）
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
            alert("备份失败", error.localizedDescription)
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

    private func alert(_ title: String, _ body: String) {
        let a = UIAlertController(title: title, message: body, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default))
        present(a, animated: true)
    }

    /// 网页画布导出的图片（base64）→ 临时文件 → 系统分享面板（可选微信）
    private func exportImage(dataUrl: String, filename: String) {
        var b64 = dataUrl
        if let range = b64.range(of: "base64,") {
            b64 = String(b64[range.upperBound...])
        }
        guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
              let image = UIImage(data: data) else {
            alert("出图失败", "图片数据无法解析")
            return
        }
        // 按真实图片类型决定扩展名，避免微信/相册识别成损坏文件
        let ext = PhotoBridge.isJPEG(data) ? "jpg" : "png"
        var base = filename
        if let dot = base.lastIndex(of: ".") { base = String(base[base.startIndex..<dot]) }
        let safeName = (base.isEmpty ? "记账本" : base).replacingOccurrences(of: "/", with: "-") + "." + ext
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        do {
            try data.write(to: url, options: .atomic)
            _ = image
            presentShare(url)
        } catch {
            alert("保存失败", error.localizedDescription)
        }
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
}

// MARK: - 票据原图：存 Documents/Photos，按需读回 base64

final class PhotoBridge: NSObject, WKScriptMessageHandlerWithReply {

    private lazy var dir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func isJPEG(_ data: Data) -> Bool {
        guard data.count > 2 else { return false }
        return data[0] == 0xFF && data[1] == 0xD8
    }

    private static func stripPrefix(_ s: String) -> String {
        if let r = s.range(of: "base64,") { return String(s[r.upperBound...]) }
        return s
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any],
              let op = body["op"] as? String else {
            replyHandler(nil, "参数错误")
            return
        }
        let id = (body["id"] as? String) ?? ""

        switch op {
        case "save":
            guard !id.isEmpty, let dataUrl = body["data"] as? String else {
                replyHandler(nil, "参数错误"); return
            }
            guard let data = Data(base64Encoded: PhotoBridge.stripPrefix(dataUrl),
                                  options: .ignoreUnknownCharacters) else {
                replyHandler(nil, "图片解码失败"); return
            }
            do {
                try data.write(to: dir.appendingPathComponent(id + ".jpg"), options: .atomic)
                let info: [String: Any] = ["ok": true, "bytes": data.count]
                replyHandler(info, nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }

        case "load":
            guard !id.isEmpty else { replyHandler("", nil); return }
            if let data = try? Data(contentsOf: dir.appendingPathComponent(id + ".jpg")) {
                replyHandler(data.base64EncodedString(), nil)
            } else {
                replyHandler("", nil)
            }

        case "del":
            guard !id.isEmpty else { replyHandler(["ok": true], nil); return }
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(id + ".jpg"))
            replyHandler(["ok": true], nil)

        case "clear":
            let items = (try? FileManager.default.contentsOfDirectory(at: dir,
                                                                     includingPropertiesForKeys: nil)) ?? []
            for u in items { try? FileManager.default.removeItem(at: u) }
            replyHandler(["ok": true], nil)

        default:
            replyHandler(nil, "未知操作")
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