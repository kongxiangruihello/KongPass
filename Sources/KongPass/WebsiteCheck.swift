import SwiftUI
import VaultCore

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling,nil)
        } else { completionHandler(.cancelAuthenticationChallenge,nil) }
    }
}

struct WebsiteCheck: View {
    let url: URL
    @State private var confirm = false
    @State private var result = ""
    @State private var running = false
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(verbatim:url.host ?? "").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(running ? "检查中…" : "检查首页…") { confirm = true }.disabled(running)
            }
            if !result.isEmpty { Text(result).font(.caption).foregroundStyle(.secondary) }
        }
        .alert("单次联网检查网站首页？",isPresented:$confirm) {
            Button("取消",role:.cancel) {}
            Button("检查") { running = true }
        } message: {
            Text("\(url.absoluteString)\n网站可看到您的网络地址。只请求首页，不发送登录信息或保存的网址路径，不跟随跳转。结果不能证明登录页有效。")
        }
        .task(id:running) {
            guard running else { return }
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.urlCache = nil
            config.timeoutIntervalForResource = 10
            let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
            defer { session.invalidateAndCancel(); running = false }
            var request = URLRequest(url:url)
            request.httpMethod = "HEAD"
            do {
                let (_,response) = try await session.data(for:request)
                guard let http = response as? HTTPURLResponse else { throw Failure.invalid }
                result = "HTTP \(http.statusCode) · " + WebsiteReview.summary(http.statusCode)
            } catch { result = "未确认可用性，请检查网络或稍后重试。" }
        }
    }
}
