import SwiftUI
import VaultCore

final class Transfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let size: Int64
    private let report: @Sendable (Int64) -> Void
    private var lastReport = 0.0
    private var pending: CheckedContinuation<(URL,URLResponse),Error>?
    init(_ size: Int, report: @escaping @Sendable (Int64) -> Void) {
        self.size = Int64(size)
        self.report = report
    }
    func fetch(_ url: URL) async throws -> (URL,URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            let session = URLSession(configuration:.ephemeral,delegate:self,delegateQueue:nil)
            session.downloadTask(with:url).resume()
            session.finishTasksAndInvalidate()
        }
    }
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?) -> Void) {
        guard let url = request.url, Release.downloadURL(url) else { completionHandler(nil); return }
        completionHandler(request)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten total: Int64,totalBytesExpectedToWrite expected: Int64) {
        guard total <= size else { downloadTask.cancel(); return }
        let now = ProcessInfo.processInfo.systemUptime
        if total == size || now - lastReport >= 0.1 {
            lastReport = now
            report(total)
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,didFinishDownloadingTo location: URL) {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        do {
            guard let response = downloadTask.response else { throw Failure.invalid }
            try FileManager.default.moveItem(at:location,to:temp)
            pending?.resume(returning:(temp,response))
        } catch { pending?.resume(throwing:error) }
        pending = nil
    }
    func urlSession(_ session: URLSession,task: URLSessionTask,didCompleteWithError error: Error?) {
        pending?.resume(throwing:error ?? Failure.invalid)
        pending = nil
    }
}

struct UpdateProgress: View {
    @ObservedObject var updates: Updates
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                Image(systemName:"arrow.down.circle.fill").font(.system(size:36)).foregroundStyle(.teal)
                VStack(alignment:.leading,spacing:4) {
                    Text("KongPass  " + updates.targetVersion).font(.title3.bold())
                    Text(updates.status).foregroundStyle(.secondary)
                }
                Spacer()
                Text(updates.stage == 0 ? "\(100 * updates.received / max(1,updates.total))%" : "步骤 \(updates.stage)/5")
                    .monospacedDigit()
            }
            if updates.stage == 0 {
                ProgressView(value:Double(updates.received),total:Double(max(1,updates.total)))
                Text("\(updates.received.formatted(.byteCount(style:.file))) / \(updates.total.formatted(.byteCount(style:.file)))")
                    .monospacedDigit()
                if updates.rate > 0 {
                    Text("平均 \(updates.rate.formatted(.byteCount(style:.file)))/秒 · 预计剩余 \((updates.total-updates.received+updates.rate-1)/updates.rate) 秒")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing:6) {
                    ForEach(0..<5,id:\.self) { n in
                        VStack(spacing:7) {
                            Capsule().fill(n < updates.stage ? Color.teal : Color.secondary.opacity(0.2)).frame(height:5)
                            Text(["校验","解压","验证","替换","重启"][n]).font(.caption)
                                .foregroundStyle(n == updates.stage-1 ? Color.primary : Color.secondary)
                        }
                    }
                }
            }
            Divider()
            Text("保险箱已锁定。更新完成后将自动重新打开 KongPass。").font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(width:450).tint(.teal)
    }
}
