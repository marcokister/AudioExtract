import AppKit

/// Zustand für Punkt, Auswahlfenster und Menü. Verarbeitet abgelegte Dateien nacheinander.
final class ExtractModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case working(index: Int, total: Int, name: String, progress: Double)
        case finished(ok: Bool)
    }

    @Published var format: OutputFormat {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: "outputFormat") }
    }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message = "Videos auf den Punkt ziehen"
    @Published private(set) var lastOutput: URL?
    /// Gerade wird etwas über den Punkt bzw. das Fenster gezogen.
    @Published var dropTargeted = false

    /// Wird nach Abschluss eines Stapels mit Fehlern aufgerufen (Datei, Grund).
    var onErrors: (([(String, String)]) -> Void)?

    private let work = DispatchQueue(label: "AudioExtract.work")
    private var pending: [URL] = []
    private var running = false
    private var total = 0
    private var finished = 0
    private var created: [URL] = []
    private var errors: [(String, String)] = []
    private var resetItem: DispatchWorkItem?

    init() {
        let saved = UserDefaults.standard.string(forKey: "outputFormat").flatMap(OutputFormat.init(rawValue:))
        format = (saved?.isAvailable ?? false) ? saved! : .m4a
    }

    var isWorking: Bool { running }

    /// Fügt Dateien zum Stapel hinzu. Kommen während der Arbeit neue dazu, werden sie angehängt.
    func enqueue(_ urls: [URL]) {
        let files = urls.filter { $0.isFileURL }
        guard !files.isEmpty else { return }
        resetItem?.cancel()
        pending.append(contentsOf: files)
        total += files.count
        if !running {
            running = true
            created = []
            errors = []
            next()
        } else if case .working(let i, _, let name, let p) = phase {
            phase = .working(index: i, total: total, name: name, progress: p)
        }
    }

    private func next() {
        guard !pending.isEmpty else { return complete() }
        let source = pending.removeFirst()
        let index = finished + 1, format = self.format
        phase = .working(index: index, total: total, name: source.lastPathComponent, progress: 0)
        message = total > 1 ? "\(index) von \(total): \(source.lastPathComponent)" : source.lastPathComponent
        work.async { [weak self] in
            let result = Result {
                try Extractor.extract(source, format: format) { p in
                    DispatchQueue.main.async {
                        guard let self, case .working(let i, let t, let n, _) = self.phase else { return }
                        self.phase = .working(index: i, total: t, name: n, progress: p)
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let url): self.created.append(url); self.lastOutput = url
                case .failure(let error): self.errors.append((source.lastPathComponent, error.localizedDescription))
                }
                self.finished += 1
                self.next()
            }
        }
    }

    private func complete() {
        running = false
        let ok = errors.isEmpty
        if created.count == 1 && ok {
            message = "Erstellt: \(created[0].lastPathComponent)"
        } else if ok {
            message = "\(created.count) Audiodateien erstellt"
        } else if created.isEmpty {
            message = errors.count == 1 ? "Fehler: \(errors[0].1)" : "\(errors.count) Dateien fehlgeschlagen"
        } else {
            message = "\(created.count) erstellt, \(errors.count) fehlgeschlagen"
        }
        phase = .finished(ok: ok)
        if !ok { onErrors?(errors) }
        total = 0
        finished = 0
        // Häkchen bzw. Kreuz nach kurzer Zeit wieder ausblenden.
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.running else { return }
            self.phase = .idle
        }
        resetItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (ok ? 2.5 : 5), execute: item)
    }

    func revealLast() {
        guard let url = lastOutput, FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
