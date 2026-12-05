import Foundation
import UniformTypeIdentifiers
import WebKit

/// Liefert Inhalte für das eigene URL-Schema `mark:` an die Vorschau:
///
/// - `mark://app/<pfad>` – Dateien aus `Contents/Resources/web` im App-Bündel
/// - `mark://doc/<absoluter pfad>` – Bilder und Medien neben dem Dokument (relative Pfade
///   im Markdown werden über `<base href="mark://doc/…/">` aufgelöst)
///
/// Nichts wird aus dem Netz geladen; Dokumentdateien nur für Bild- und Medientypen.
final class MarkSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "mark"

    private static let webRoot: URL? = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true)

    private static let allowedDocumentTypes: [UTType] = [.image, .movie, .audio, .pdf]

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let file = resolve(url) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        do {
            let data = try Data(contentsOf: file)
            let type = UTType(filenameExtension: file.pathExtension)
            let mime = type?.preferredMIMEType ?? "application/octet-stream"
            let isText = type?.conforms(to: .text) ?? false
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": isText ? "\(mime); charset=utf-8" : mime,
                    "Content-Length": "\(data.count)",
                    "Cache-Control": "no-cache",
                ]
            )!
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        } catch {
            task.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    private func resolve(_ url: URL) -> URL? {
        let path = url.path(percentEncoded: false)
        switch url.host {
        case "app":
            guard let root = Self.webRoot else { return nil }
            let file = root.appendingPathComponent(String(path.drop(while: { $0 == "/" }))).standardizedFileURL
            guard file.path.hasPrefix(root.standardizedFileURL.path + "/") else { return nil }
            return file
        case "doc":
            let file = URL(fileURLWithPath: path).standardizedFileURL
            guard let type = UTType(filenameExtension: file.pathExtension),
                  Self.allowedDocumentTypes.contains(where: { type.conforms(to: $0) })
            else { return nil }
            return file
        default:
            return nil
        }
    }

    /// Basis-URL für relative Pfade eines Dokuments.
    static func baseURL(forDocumentAt fileURL: URL?) -> String {
        guard let dir = fileURL?.deletingLastPathComponent() else { return "mark://app/" }
        var components = URLComponents()
        components.scheme = scheme
        components.host = "doc"
        components.path = dir.path.hasSuffix("/") ? dir.path : dir.path + "/"
        return components.string ?? "mark://app/"
    }
}
