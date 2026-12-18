// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import CryptoKit
import Foundation

struct Release: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let digest: String?
        let size: Int64
    }
    let tag_name: String
    let html_url: URL
    let assets: [Asset]
    var version: Version { Version(tag_name) }
}

enum GitHub {
    /// nil quando o repositório ainda não tem versões publicadas.
    static func latest(_ repo: String) async throws -> Release? {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!, timeoutInterval: 15)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard code == 200 else { throw ShellError(message: "O GitHub respondeu \(code).") }
        return try JSONDecoder().decode(Release.self, from: data)
    }
}

final class Downloader: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Double) -> Void
    private var done: CheckedContinuation<URL, Error>?
    private var result: Result<URL, Error>?
    private let expected: Int64
    private init(expected: Int64, onProgress: @escaping (Double) -> Void) { self.expected = expected; self.onProgress = onProgress }

    /// Descarrega e confirma o SHA-256 publicado. Sem resumo publicado, recusa.
    static func fetch(_ asset: Release.Asset, progress: @escaping (Double) -> Void) async throws -> (file: URL, sha256: String) {
        guard let digest = asset.digest, digest.hasPrefix("sha256:") else { throw ShellError(message: "A versão não traz o SHA-256 para a confirmar.") }
        let d = Downloader(expected: asset.size, onProgress: progress)
        let session = URLSession(configuration: .ephemeral, delegate: d, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let file = try await withCheckedThrowingContinuation { c in
            d.done = c
            session.downloadTask(with: asset.browser_download_url).resume()
        }
        let sum = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard digest == "sha256:" + sum else {
            try? FileManager.default.removeItem(at: file)
            throw ShellError(message: "A descarga não corresponde ao original e foi apagada. Tenta outra vez.")
        }
        return (file, sum)
    }

    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) {
        onProgress(min(1, Double(w) / Double(max(1, e > 0 ? e : expected))))
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo tmp: URL) {
        result = Result {
            guard (t.response as? HTTPURLResponse)?.statusCode == 200 else { throw ShellError(message: "A descarga falhou.") }
            let to = FileManager.default.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString).dmg")
            try FileManager.default.moveItem(at: tmp, to: to)
            return to
        }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        done?.resume(with: error.map { .failure($0) } ?? result ?? .failure(ShellError(message: "A descarga falhou.")))
        done = nil
    }
}
