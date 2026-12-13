import SwiftUI

enum Layout {
    static let dotSize: CGFloat = 40
    static let padding: CGFloat = 8
    static let headerHeight: CGFloat = dotSize + 2 * padding
    static let panelWidth: CGFloat = 260
}

enum Palette {
    static let amber = Color(red: 1.00, green: 0.62, blue: 0.28)
    static let red = Color(red: 1.00, green: 0.27, blue: 0.25)
    static let crimson = Color(red: 0.84, green: 0.08, blue: 0.27)
    static let rose = Color(red: 1.00, green: 0.38, blue: 0.52)
    static let glowLight = Color(red: 1.00, green: 0.80, blue: 0.62)
}

/// Der runde Punkt: roter Farbverlaufs-Ring, dunkler Glas-Kern,
/// Download-Pfeil über einer Wellenform. Zeigt beim Arbeiten den Fortschritt.
struct DotShape: View {
    var size: CGFloat = Layout.dotSize
    var phase: ExtractModel.Phase = .idle
    var targeted = false

    var body: some View {
        let ring = max(2, size * 0.085)
        ZStack {
            Circle()
                .fill(AngularGradient(colors: [Palette.amber, Palette.red, Palette.crimson, Palette.rose, Palette.amber],
                                      center: .center))
            Circle()
                .inset(by: ring)
                .fill(RadialGradient(colors: [Color(red: 0.36, green: 0.10, blue: 0.12),
                                              Color(red: 0.11, green: 0.02, blue: 0.04)],
                                     center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: size * 0.6))
            Circle()
                .inset(by: ring + 1)
                .fill(LinearGradient(colors: [Color.white.opacity(0.22), Color.clear],
                                     startPoint: .top, endPoint: .center))
            if targeted {
                Circle().inset(by: ring).fill(Color.white.opacity(0.18))
                Circle().strokeBorder(Color.white, lineWidth: ring)
            }
            content
            if case .working(_, _, _, let progress) = phase {
                Circle()
                    .inset(by: ring / 2)
                    .trim(from: 0, to: max(0.02, progress))
                    .stroke(Color.white, style: StrokeStyle(lineWidth: ring, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .finished(let ok):
            Image(systemName: ok ? "checkmark" : "exclamationmark")
                .font(.system(size: size * 0.42, weight: .heavy))
                .foregroundColor(ok ? Color(red: 0.45, green: 1.0, blue: 0.55) : Palette.glowLight)
        case .working(let index, let total, _, _) where total > 1:
            Text("\(index)/\(total)")
                .font(.system(size: size * 0.26, weight: .bold).monospacedDigit())
                .foregroundColor(Palette.glowLight)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, size * 0.15)
        default:
            VStack(spacing: -size * 0.02) {
                Image(systemName: "arrow.down")
                    .font(.system(size: size * 0.27, weight: .heavy))
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.36, weight: .bold))
            }
            .foregroundStyle(LinearGradient(colors: [Palette.glowLight, Palette.amber, Palette.red],
                                            startPoint: .top, endPoint: .bottom))
            .shadow(color: Palette.red.opacity(0.7), radius: size * 0.08)
        }
    }
}

/// Punkt, der dem Modell folgt.
struct LiveDot: View {
    @ObservedObject var model: ExtractModel
    var body: some View { DotShape(phase: model.phase, targeted: model.dropTargeted) }
}

/// Merkt sich die Zeile unter der Maus (ohne @State, damit es auch nur mit den
/// Command Line Tools ohne SwiftUI-Makro-Plugins baut).
final class HoverModel: ObservableObject {
    @Published var key: String?
}

/// Deckkraft von Punkt und Auswahlfenster (gespeichert in den Einstellungen).
final class PanelSettings: ObservableObject {
    static let minOpacity = 0.25
    @Published var opacity: Double {
        didSet { UserDefaults.standard.set(opacity, forKey: "panelOpacity"); onChange?(opacity) }
    }
    var onChange: ((Double) -> Void)?

    init() {
        let saved = UserDefaults.standard.object(forKey: "panelOpacity") as? Double ?? 1
        opacity = min(1, max(Self.minOpacity, saved))
    }
}

struct PanelView: View {
    @ObservedObject var model: ExtractModel
    @ObservedObject var hover: HoverModel
    @ObservedObject var settings: PanelSettings
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Kopfzeile: Punkt (klicken = zuklappen) und Titel. Ziehen verschiebt das Fenster.
            HStack(spacing: 8) {
                LiveDot(model: model).help("Klicken zum Zuklappen")
                Text("AudioExtract").font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            .frame(height: Layout.headerHeight)
            .padding(.horizontal, Layout.padding)

            Label("Ausgabeformat", systemImage: "waveform")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, Layout.padding + 2)
                .padding(.bottom, 3)
            ForEach(OutputFormat.allCases) { f in
                FormatRow(format: f, selected: model.format == f, hovering: hover.key == f.rawValue,
                          onHover: { hover.key = $0 ? f.rawValue : (hover.key == f.rawValue ? nil : hover.key) }) {
                    model.format = f
                }
                .disabled(!f.isAvailable)
            }

            Divider().padding(.horizontal, Layout.padding).padding(.vertical, 6)

            // Status der letzten bzw. laufenden Verarbeitung
            Button(action: { model.revealLast() }) {
                HStack(spacing: 6) {
                    Image(systemName: statusSymbol)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .frame(width: 14)
                    Text(model.message)
                        .font(.system(size: 11))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Layout.padding + 2)
            .help(model.lastOutput == nil ? "Videos auf den Punkt ziehen. Die Audiodatei landet im selben Ordner."
                                          : "Klicken, um die letzte Audiodatei im Finder zu zeigen")

            Divider().padding(.horizontal, Layout.padding).padding(.vertical, 6)

            // Transparenz-Schieber
            HStack(spacing: 6) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Slider(value: $settings.opacity, in: PanelSettings.minOpacity...1)
                    .controlSize(.small)
                Text("\(Int((settings.opacity * 100).rounded())) %")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundColor(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, Layout.padding + 2)
            .help("Transparenz von Punkt und Fenster")

            // Autostart-Schalter
            HStack(spacing: 6) {
                Image(systemName: "power")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text(loginItem.needsApproval ? "Autostart (in Einstellungen erlauben)" : "Beim Anmelden starten")
                    .font(.system(size: 12))
                Spacer()
                Toggle("", isOn: Binding(get: { loginItem.enabled }, set: { loginItem.set($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            .padding(.horizontal, Layout.padding + 2)
            .padding(.top, 6)
            .help("AudioExtract automatisch starten, wenn du dich anmeldest")
        }
        .padding(.bottom, 8)
        .frame(width: Layout.panelWidth, alignment: .leading)
    }

    private var statusSymbol: String {
        switch model.phase {
        case .working: return "hourglass"
        case .finished(let ok): return ok ? "checkmark.circle" : "exclamationmark.triangle"
        case .idle: return model.lastOutput == nil ? "arrow.down.doc" : "doc.text.magnifyingglass"
        }
    }
}

struct FormatRow: View {
    let format: OutputFormat
    let selected: Bool
    let hovering: Bool
    let onHover: (Bool) -> Void
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(selected ? 1 : 0)
                    .frame(width: 12)
                Text(format.title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .frame(width: 38, alignment: .leading)
                Text(format.isAvailable ? format.detail : "nicht verfügbar")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 5)
                .fill(hovering ? Color.primary.opacity(0.1) : (selected ? Palette.red.opacity(0.18) : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Layout.padding - 4)
        .onHover(perform: onHover)
    }
}
