import SwiftUI
import WebKit

/// The login and bearer credential stay in the app's official-site WebKit session.
/// The web page never receives a native HID or filesystem message handler.
@MainActor
final class HardwareSession: NSObject, WKNavigationDelegate {
    let web: WKWebView
    let origin = URL(string: "https://eqhub.feaulle.com/")!
    var onChange: ((String?) -> Void)?
    var onLoadFailure: ((String) -> Void)?
    private(set) var subject: String?
    private(set) var resolvedAccount = false
    private var loaded = false
    private var wantsLogin = false
    private var checking = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.load(URLRequest(url: origin))
    }

    func login() {
        wantsLogin = true
        if loaded { Task { await refresh() } }
        else if !web.isLoading { web.load(URLRequest(url: origin)) }
    }

    private static let accountScript = """
        function currentAccount() {
            if (location.origin !== 'https://eqhub.feaulle.com') return null;
            try {
                const user = JSON.parse(localStorage.getItem('user_info'));
                const token = JSON.parse(localStorage.getItem('auth_token'));
                return user && typeof token === 'string' && token && user.id != null ? String(user.id) : null;
            } catch (_) { return null; }
        }
        """

    func refresh() async {
        guard loaded, !checking else { return }
        checking = true
        defer { checking = false }
        let source = Self.accountScript + """
            const account = currentAccount();
            if (!account && ask && !document.querySelector('[role="dialog"]')) {
                [...document.querySelectorAll('button')].find(b => b.textContent.trim() === '登录')?.click();
            }
            return account || '';
            """
        guard let result = try? await web.callAsyncJavaScript(source, arguments: ["ask": wantsLogin], in: nil, contentWorld: .page) as? String else { return }
        let next = result.isEmpty ? nil : result
        if next != nil { wantsLogin = false }
        let first = !resolvedAccount
        resolvedAccount = true
        if first || next != subject { subject = next; onChange?(next) }
    }

    func endLoginPrompt() { wantsLogin = false }

    private enum RequestMethod: String { case get = "GET", post = "POST", delete = "DELETE" }

    func request(_ path: String, payload: [String: Any]? = nil, context: String? = nil, account: String) async throws -> [String: Any] {
        try await send(path, method: payload == nil ? .get : .post, payload: payload, context: context, account: account)
    }

    func deletePersonalConfiguration(at path: String, account: String) async throws {
        _ = try await send(path, method: .delete, account: account)
    }

    private func send(_ path: String, method: RequestMethod, payload: [String: Any]? = nil, context: String? = nil, account: String) async throws -> [String: Any] {
        guard loaded, subject == account else { throw HardwareIssue("请先登录绯乐账号。") }
        let script = Self.accountScript + """
            if (currentAccount() !== account) return JSON.stringify({error:'绯乐账号已改变，请重新确认。'});
            const headers = {'X-User-Type':'frontend','Authorization':'Bearer '+JSON.parse(localStorage.getItem('auth_token'))};
            if (ctx) headers['X-Device-Context'] = ctx;
            if (body) headers['Content-Type'] = 'application/json';
            let response, reply;
            try {
                response = await fetch('https://api.feaulle.com/api/v1'+path, {
                    method, headers, body: body ? JSON.stringify(body) : undefined,
                    credentials:'include', redirect:'error', cache:'no-store', signal: AbortSignal.timeout(15000)
                });
            } catch (error) {
                const timedOut = error.name === 'TimeoutError' || error.name === 'AbortError';
                return JSON.stringify({error: timedOut ? '绯乐服务响应超时，请稍后重试。' : '无法连接绯乐服务，请检查网络后重试。'});
            }
            try {
                reply = await response.json();
            } catch {
                return JSON.stringify({error:'官网返回了无法读取的响应（HTTP '+response.status+'），请稍后重试。',status:response.status});
            }
            if (currentAccount() !== account) return JSON.stringify({error:'绯乐账号已改变，请重新确认。'});
            if (!response.ok || reply?.code !== 200 || (method === 'DELETE' && response.status !== 200)) {
                const message = [reply?.error, reply?.msg].find(value => typeof value === 'string' && value.trim());
                return JSON.stringify({error:message || ('官网返回 '+response.status), status:response.status, code:reply?.code});
            }
            return JSON.stringify({data:reply.data});
            """
        let arguments: [String: Any] = ["account": account, "path": path, "method": method.rawValue,
                                       "body": payload as Any? ?? NSNull(), "ctx": context ?? ""]
        let output: Any?
        do { output = try await web.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page) }
        catch {
            throw HardwareIssue(method == .delete ? "未收到官网删除回执，请先同步确认结果。" : "官网登录页面无法执行请求，请在设置中重新加载登录页。")
        }
        guard subject == account else { throw HardwareIssue("绯乐账号已改变，请重新确认。") }
        guard let string = output as? String, let data = string.data(using: .utf8),
              let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HardwareIssue("无法读取官网返回的数据，请稍后重试。")
        }
        if let error = value["error"] as? String {
            if (value["status"] as? Int) == 401 || [401, 1007].contains(value["code"] as? Int ?? 0) {
                subject = nil; onChange?(nil)
                // Let the vendor's own session bootstrap renew or invalidate its saved credential.
                loaded = false
                web.load(URLRequest(url: origin))
            }
            throw HardwareIssue(error)
        }
        return value
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame == true else {
            decisionHandler(action.targetFrame == nil ? .cancel : .allow)
            return
        }
        let url = action.request.url
        decisionHandler(url?.scheme == "https" && url?.host == origin.host && (url?.port == nil || url?.port == 443) ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loaded = false }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        Task { await refresh() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loaded = false
        if (error as NSError).code != NSURLErrorCancelled { onLoadFailure?("官网登录页暂未加载，请检查网络后重试。") }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        resolvedAccount = false
        subject = nil
        onChange?(nil)
        web.load(URLRequest(url: origin))
    }
}

private struct AccountPage: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct HardwareAccountView: View {
    @ObservedObject var controller: HardwareController
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("绯乐账号").font(.headline)
                    Label("eqhub.feaulle.com", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("重新加载") { controller.reloadAccount() }
                Button("完成") { controller.showAccount = false }.keyboardShortcut(.cancelAction)
            }.padding()
            Divider()
            if let error = controller.accountError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).padding().frame(maxWidth: .infinity, alignment: .leading)
            }
            AccountPage(web: controller.session.web)
        }
        .frame(minWidth: 640, idealWidth: 840, minHeight: 440, idealHeight: 590)
        .onDisappear { controller.session.endLoginPrompt() }
    }
}
