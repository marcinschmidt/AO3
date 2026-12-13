import Foundation

/// Appearance of the in-app reader.
public struct ReaderStyle: Codable, Hashable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable {
        case light, sepia, dark, black

        public var label: String {
            switch self {
            case .light: return "Jasny"
            case .sepia: return "Sepia"
            case .dark: return "Ciemny"
            case .black: return "Czarny (OLED)"
            }
        }

        var colors: (background: String, text: String, muted: String, link: String) {
            switch self {
            case .light: return ("#ffffff", "#1c1c1e", "#6e6e73", "#0a58ca")
            case .sepia: return ("#f4ecd8", "#3b2f22", "#7a6a55", "#8a4b0f")
            case .dark: return ("#1c1c1e", "#e5e5ea", "#98989d", "#6fb1ff")
            case .black: return ("#000000", "#d1d1d6", "#8e8e93", "#6fb1ff")
            }
        }
    }

    public enum Font: String, Codable, CaseIterable, Sendable {
        case system, serif, charter, rounded, mono

        public var label: String {
            switch self {
            case .system: return "Systemowa"
            case .serif: return "Szeryfowa (Georgia)"
            case .charter: return "Charter"
            case .rounded: return "Zaokrąglona"
            case .mono: return "Maszynowa"
            }
        }

        var css: String {
            switch self {
            case .system: return "-apple-system, system-ui, sans-serif"
            case .serif: return "Georgia, 'Times New Roman', serif"
            case .charter: return "Charter, 'Iowan Old Style', Georgia, serif"
            case .rounded: return "ui-rounded, -apple-system, sans-serif"
            case .mono: return "ui-monospace, Menlo, monospace"
            }
        }
    }

    /// Font size in points.
    public var fontSize: Double
    public var lineHeight: Double
    public var font: Font
    public var theme: Theme
    /// Side margins in points.
    public var margin: Double
    public var justify: Bool

    public init(fontSize: Double = 19, lineHeight: Double = 1.55, font: Font = .charter,
                theme: Theme = .light, margin: Double = 20, justify: Bool = false) {
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.font = font
        self.theme = theme
        self.margin = margin
        self.justify = justify
    }

    public static let fontSizeRange: ClosedRange<Double> = 12...40

    /// Page background as "#rrggbb", for the area around the web view.
    public var backgroundHex: String { theme.colors.background }
    public var textHex: String { theme.colors.text }
    public var isDark: Bool { theme == .dark || theme == .black }

    public var css: String {
        let colors = theme.colors
        return """
        :root { color-scheme: \(theme == .light || theme == .sepia ? "light" : "dark"); }
        html { -webkit-text-size-adjust: 100%; }
        body { background: \(colors.background); color: \(colors.text);
               font-family: \(font.css); font-size: \(fontSize)px; line-height: \(lineHeight);
               margin: 0; padding: 24px \(margin)px 80px; text-align: \(justify ? "justify" : "start");
               -webkit-hyphens: \(justify ? "auto" : "manual"); word-wrap: break-word; }
        h1, h2 { line-height: 1.25; text-align: center; }
        h1 { font-size: 1.3em; margin: 0.5em 0 1em; }
        p { margin: 0 0 0.9em; }
        a { color: \(colors.link); }
        img { max-width: 100%; height: auto; }
        blockquote { margin: 1em 1.2em; }
        hr { border: none; border-top: 1px solid \(colors.muted); margin: 2em 25%; }
        table { max-width: 100%; display: block; overflow-x: auto; }
        aside.notes { font-size: 0.85em; color: \(colors.muted); border-left: 3px solid \(colors.muted);
                      padding: 0.2em 0 0.2em 0.9em; margin: 1em 0 1.5em; }
        aside.notes summary { cursor: pointer; font-weight: 600; }
        .chapter-nav { text-align: center; color: \(colors.muted); font-size: 0.8em; margin-top: 3em; }
        """
    }
}

/// Builds the HTML page shown in the reader's web view.
public enum ReaderDocument {
    /// Name of the WKScriptMessageHandler receiving scroll progress (0...1).
    public static let progressHandler = "progress"

    public static func html(for chapter: Chapter, of work: WorkSummary, style: ReaderStyle,
                            restoreFraction: Double = 0, showNotes: Bool = true) -> String {
        var notes = ""
        if showNotes, let text = chapter.notesHTML, !text.isEmpty {
            notes = "<aside class=\"notes\"><details><summary>Notatki autora</summary>\(text)</details></aside>"
        }
        var endNotes = ""
        if showNotes, let text = chapter.endNotesHTML, !text.isEmpty {
            endNotes = "<aside class=\"notes\"><details><summary>Notatki końcowe</summary>\(text)</details></aside>"
        }
        let fraction = min(max(restoreFraction, 0), 1)
        return """
        <!DOCTYPE html>
        <html lang="\(EPUBBuilder.languageCode(work.language))">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>\(style.css)</style>
        </head>
        <body>
        <h1>\(xml(chapter.title))</h1>
        \(notes)
        <article>\(chapter.html)</article>
        \(endNotes)
        <p class="chapter-nav">Rozdział \(chapter.index) z \(work.chapterLabel)</p>
        <script>
        (function() {
          function maxScroll() { return Math.max(1, document.documentElement.scrollHeight - window.innerHeight); }
          window.addEventListener('load', function() { window.scrollTo(0, \(fraction) * maxScroll()); });
          var timer = null;
          window.addEventListener('scroll', function() {
            if (timer) { return; }
            timer = setTimeout(function() {
              timer = null;
              var value = Math.min(1, Math.max(0, window.scrollY / maxScroll()));
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(progressHandler)) {
                window.webkit.messageHandlers.\(progressHandler).postMessage(value);
              }
            }, 400);
          }, { passive: true });
        })();
        </script>
        </body>
        </html>
        """
    }
}
