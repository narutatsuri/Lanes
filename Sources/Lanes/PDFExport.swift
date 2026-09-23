import AppKit
import WebKit

/// Markdown to a paginated PDF, through the same page the rendered view
/// uses — marked for the markdown, KaTeX for the maths — so a report looks
/// like the column it came from. Runs in a web view inside a window that
/// is never ordered in: a web view has to belong to a window to print, and
/// a window that is never shown is the one kind that cannot disturb the
/// screen (see Jot's measuring window).
@MainActor
final class PDFExport: NSObject, WKNavigationDelegate {
    private var window: NSWindow?
    private var webView: WKWebView?
    private var markdown = ""
    private var destination: URL?
    private var completion: ((Bool) -> Void)?
    private static var live: PDFExport?

    /// Light palette regardless of the app's theme: a PDF is paper.
    private static let palette: [String: String] = [
        "ink": "rgb(0, 0, 0)", "ink-dim": "rgba(0, 0, 0, 0.55)", "rule": "rgba(0, 0, 0, 0.25)",
        "tint": "rgba(0, 0, 0, 0.06)", "tint-soft": "rgba(0, 0, 0, 0.04)",
        "code-ink": "rgb(115, 41, 42)", "link": "rgb(20, 68, 143)", "scheme": "light",
    ]

    static func export(markdown: String, to url: URL, completion: @escaping (Bool) -> Void) {
        let job = PDFExport()
        live = job                       // held until it finishes
        job.run(markdown: markdown, to: url) { ok in
            live = nil
            completion(ok)
        }
    }

    private func run(markdown: String, to url: URL, completion: @escaping (Bool) -> Void) {
        self.markdown = MarkdownPreview.prepared(ImageStore.inlined(markdown))
        self.destination = url
        self.completion = completion
        guard let html = Bundle.main.url(forResource: "render", withExtension: "html", subdirectory: "web") else {
            completion(false); return
        }
        // US Letter width in points, less margins: what the print op will use.
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 612 - 72, height: 792 - 72))
        view.navigationDelegate = self
        let host = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        host.contentView = view
        window = host
        webView = view
        view.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let vars = (try? JSONSerialization.data(withJSONObject: Self.palette)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let json = (try? JSONSerialization.data(withJSONObject: [markdown])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        // On paper a picture is an illustration, not the page: half the
        // column, never wider than it is on disk.
        let printCSS = "var s = document.createElement('style');"
            + " s.textContent = 'img { max-width: 50% !important; height: auto; }';"
            + " document.head.appendChild(s);"
        webView.evaluateJavaScript("\(printCSS) window.applyTheme(\(vars)); window.renderMarkdown(\(json)[0]);") { _, _ in
            self.waitForFonts(attempt: 0)
        }
    }

    /// KaTeX loads its fonts lazily; printing before they arrive drops glyphs
    /// (an integral sign vanished this way once). Poll the font set, briefly.
    private func waitForFonts(attempt: Int) {
        guard let webView else { finish(false); return }
        webView.evaluateJavaScript("document.fonts.status") { status, _ in
            if (status as? String) == "loaded" || attempt >= 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.print() }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.waitForFonts(attempt: attempt + 1) }
            }
        }
    }

    private func print() {
        guard let webView, let destination, let window else { finish(false); return }
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 612, height: 792)
        info.topMargin = 36; info.bottomMargin = 36; info.leftMargin = 36; info.rightMargin = 36
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destination
        let op = webView.printOperation(with: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        op.view?.frame = NSRect(origin: .zero, size: info.paperSize)
        op.runModal(for: window, delegate: self,
                    didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
    }

    @objc private func printOperationDidRun(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        let exists = destination.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        if success && exists {
            finish(true)
        } else {
            // A single tall page is better than nothing.
            fallbackPDF()
        }
    }

    private func fallbackPDF() {
        guard let webView, let destination else { finish(false); return }
        webView.createPDF { result in
            switch result {
            case .success(let data):
                do { try data.write(to: destination); self.finish(true) } catch { self.finish(false) }
            case .failure:
                self.finish(false)
            }
        }
    }

    private func finish(_ ok: Bool) {
        let done = completion
        completion = nil
        webView = nil
        window = nil
        done?(ok)
    }
}
