import SwiftUI
import WebKit

enum TabID: String, CaseIterable, Identifiable {
    case ps, seaart, research
    var id: String { rawValue }
    var title: String {
        switch self { case .ps: return "Prompt Studio"; case .seaart: return "SeaArt"; case .research: return "調べ物" }
    }
    var icon: String {
        switch self { case .ps: return "text.book.closed"; case .seaart: return "photo"; case .research: return "magnifyingglass" }
    }
}

let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

/// 1つのWebViewを作って使い回す。タブを切り替えても破棄しないので再読み込みは起きない。
final class WebTab: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
    let id: TabID
    let web: WKWebView
    private var obs: NSKeyValueObservation?
    private let ud = UserDefaults.standard
    var homeURL: () -> String = { "" }

    init(id: TabID) {
        self.id = id
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()          // ログイン・Cookieを保持
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        // 書き出し(blob/dataのダウンロード)をアプリ側で受けて、共有シート(ファイルに保存など)を出す
        web.configuration.userContentController.add(self, name: "fo")
        web.configuration.userContentController.addUserScript(WKUserScript(source: WebTab.dlJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        web.customUserAgent = mobileUA
        web.allowsBackForwardNavigationGestures = true
        if #available(iOS 16.4, *) { web.isInspectable = true }
        web.navigationDelegate = self
        web.uiDelegate = self
        obs = web.observe(\.url) { [weak self] w, _ in
            if let u = w.url?.absoluteString, let s = self { s.ud.set(u, forKey: "last_" + s.id.rawValue) }
        }
    }

    func start() {
        let last = ud.string(forKey: "last_" + id.rawValue)
        load(last ?? homeURL())
    }
    func load(_ s: String) {
        guard let u = URL(string: s) else { return }
        web.load(URLRequest(url: u))
    }
    func goHome() { load(homeURL()) }

    // MARK: 入力欄の保存・復元(アプリが破棄された後の再起動用。ベストエフォート)
    private static let collectJS = """
    (function(){var r=[];document.querySelectorAll('textarea,input[type=text],input[type=search],input:not([type]),[contenteditable=true]').forEach(function(e,i){
      var v=('value' in e)?e.value:e.innerText; if(v){r.push([i,v]);}}); return JSON.stringify(r);})()
    """
    func saveFields() {
        guard let u = web.url?.absoluteString else { return }
        web.evaluateJavaScript(Self.collectJS) { [weak self] res, _ in
            guard let s = self, let str = res as? String else { return }
            s.ud.set(str, forKey: "fields_" + s.id.rawValue)
            s.ud.set(u, forKey: "fieldsurl_" + s.id.rawValue)
        }
    }
    private func restoreFields() {
        guard let u = web.url?.absoluteString,
              ud.string(forKey: "fieldsurl_" + id.rawValue) == u,
              let str = ud.string(forKey: "fields_" + id.rawValue), str != "[]" else { return }
        let js = """
        (function(d){var els=document.querySelectorAll('textarea,input[type=text],input[type=search],input:not([type]),[contenteditable=true]');
        d.forEach(function(p){var e=els[p[0]]; if(!e) return; var cur=('value' in e)?e.value:e.innerText; if(cur) return;
          if('value' in e){var proto=Object.getPrototypeOf(e);var set=Object.getOwnPropertyDescriptor(proto,'value').set; set.call(e,p[1]);}
          else{e.innerText=p[1];}
          e.dispatchEvent(new Event('input',{bubbles:true}));});})(\(str));
        """
        // ページ描画後に少し待ってから戻す
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.web.evaluateJavaScript(js, completionHandler: nil)
            self?.ud.removeObject(forKey: "fields_" + (self?.id.rawValue ?? ""))
        }
    }

    // MARK: ダウンロード(JSONの書き出しなど)
    static let dlJS = """
    (function(){
      function send(a){var n=a.getAttribute('download')||'download';
        fetch(a.href).then(function(r){return r.blob();}).then(function(b){var fr=new FileReader();
          fr.onload=function(){window.webkit.messageHandlers.fo.postMessage({name:n,data:String(fr.result).split(',')[1]||''});};fr.readAsDataURL(b);});}
      var oc=HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click=function(){ if(this.hasAttribute('download')&&/^(blob|data):/.test(this.href)){send(this);return;} return oc.apply(this,arguments); };
      document.addEventListener('click',function(e){var a=e.target.closest&&e.target.closest('a[download]');
        if(a&&/^(blob|data):/.test(a.href)){e.preventDefault();send(a);}},true);
    })();
    """
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any], let b64 = d["data"] as? String, let data = Data(base64Encoded: b64) else { return }
        var name = ((d["name"] as? String) ?? "download") as NSString
        name = name.lastPathComponent as NSString
        if name.length == 0 { name = "download" }
        shareFile(data: data, name: name as String)
    }
    func shareFile(data: Data, name: String) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fo_dl", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        do { try data.write(to: url) } catch { return }
        presentShare(url)
    }
    func presentShare(_ url: URL) {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
                  var top = (scene.windows.first { $0.isKeyWindow } ?? scene.windows.first)?.rootViewController else { return }
            while let p = top.presentedViewController { top = p }
            let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            vc.popoverPresentationController?.sourceView = top.view
            vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            top.present(vc, animated: true)
        }
    }
    // 通常のダウンロード(JSONのリンクを開いたとき・ファイルとして返ってきたとき)
    private var dlDest: [ObjectIdentifier: URL] = [:]
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        var attach = false
        if let r = navigationResponse.response as? HTTPURLResponse,
           let cd = r.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(), cd.hasPrefix("attachment") { attach = true }
        decisionHandler((attach || !navigationResponse.canShowMIMEType) ? .download : .allow)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fo_dl", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(suggestedFilename.isEmpty ? "download" : suggestedFilename)
        try? FileManager.default.removeItem(at: url)
        dlDest[ObjectIdentifier(download)] = url
        completionHandler(url)
    }
    func downloadDidFinish(_ download: WKDownload) {
        if let u = dlDest.removeValue(forKey: ObjectIdentifier(download)) { presentShare(u) }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        dlDest.removeValue(forKey: ObjectIdentifier(download))
    }

    // MARK: Delegate
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { restoreFields() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOSがメモリ不足で表示プロセスを止めた場合は、最後のURLで復帰
        start()
    }
    // ログイン用の別窓(Google・Apple等)は、元のページと連絡を取り合うので、同じ設定の別のWebViewとして重ねて表示する
    var onPopup: (WKWebView?) -> Void = { _ in }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let pop = WKWebView(frame: .zero, configuration: configuration)
        pop.customUserAgent = mobileUA
        pop.navigationDelegate = self
        pop.uiDelegate = self
        onPopup(pop)
        return pop
    }
    func webViewDidClose(_ webView: WKWebView) { onPopup(nil) }
}

final class AppModel: ObservableObject {
    @Published var current: TabID = TabID(rawValue: UserDefaults.standard.string(forKey: "cur") ?? "") ?? .seaart {
        didSet { UserDefaults.standard.set(current.rawValue, forKey: "cur") }
    }
    @Published var psURL: String { didSet { UserDefaults.standard.set(psURL, forKey: "psURL") } }
    @Published var seaartURL: String { didSet { UserDefaults.standard.set(seaartURL, forKey: "seaartURL") } }
    @Published var searchURL: String { didSet { UserDefaults.standard.set(searchURL, forKey: "searchURL") } }
    @Published var showSettings = false
    @Published var popup: WKWebView?
    @Published var toast = ""

    let tabs: [TabID: WebTab]

    init() {
        let ud = UserDefaults.standard
        psURL = ud.string(forKey: "psURL") ?? "http://192.168.0.143:8790/"
        seaartURL = ud.string(forKey: "seaartURL") ?? "https://www.seaart.ai/"
        searchURL = ud.string(forKey: "searchURL") ?? "https://www.google.com/"
        var t: [TabID: WebTab] = [:]
        for id in TabID.allCases { t[id] = WebTab(id: id) }
        tabs = t
        t[.ps]!.homeURL = { [unowned self] in self.psURL }
        t[.seaart]!.homeURL = { [unowned self] in self.seaartURL }
        t[.research]!.homeURL = { [unowned self] in self.searchURL }
        for id in TabID.allCases { t[id]!.start(); t[id]!.onPopup = { [weak self] w in DispatchQueue.main.async { self?.popup = w } } }
        if ud.bool(forKey: "firstDone") == false { showSettings = true; ud.set(true, forKey: "firstDone") }
    }

    func saveAll() { for t in tabs.values { t.saveFields() } }

    /// 現在の画面で選択中の文字を取り出す
    func selection(_ done: @escaping (String) -> Void) {
        tabs[current]!.web.evaluateJavaScript("window.getSelection().toString()") { r, _ in
            done((r as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        }
    }
    func searchSelection(translate: Bool) {
        selection { [self] s in
            guard !s.isEmpty else { toast = "文字を選択してから押してください"; return }
            let q = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
            let isCJK = s.range(of: "[\\u3040-\\u30ff\\u4e00-\\u9fff]", options: .regularExpression) != nil
            let url: String
            if translate {
                url = "https://translate.google.com/?sl=auto&tl=\(isCJK ? "en" : "ja")&text=\(q)&op=translate"
            } else {
                url = "https://www.google.com/search?q=\(q)"
            }
            current = .research
            tabs[.research]!.load(url)
        }
    }
    func copySelection() {
        selection { [self] s in
            guard !s.isEmpty else { toast = "文字を選択してから押してください"; return }
            UIPasteboard.general.string = s
            toast = "コピーしました"
        }
    }
}
