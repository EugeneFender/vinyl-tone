import SwiftUI

@main
struct VinylToneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var player = Player()
    @StateObject private var media = NowPlaying()

    var body: some Scene {
        Window("Vinyl Tone", id: "main") {
            StudioView(player: player, media: media)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Звук") {
                Button(player.enabled ? "Выключить обработку" : "Включить обработку") { player.toggle() }
                    .keyboardShortcut("p", modifiers: [.command])
                Button("Сбросить эквалайзер") { player.resetEqualizer() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private let ink = Color(red: 0.06, green: 0.067, blue: 0.075)
private let panel = Color(red: 0.098, green: 0.107, blue: 0.117)
private let inset = Color(red: 0.073, green: 0.081, blue: 0.09)
private let rule = Color.white.opacity(0.085)
private let paper = Color(red: 0.96, green: 0.94, blue: 0.90)
private let muted = Color(red: 0.64, green: 0.65, blue: 0.67)
private let brass = Color(red: 1, green: 0.72, blue: 0.40)

private struct StudioView: View {
    @ObservedObject var player: Player
    @ObservedObject var media: NowPlaying

    var body: some View {
        VStack(spacing: 20) {
            header
            mediaPanel
            HStack(alignment: .top, spacing: 16) {
                turntable
                    .frame(width: 342)
                VStack(spacing: 12) {
                    sourcePanel
                    effectPanel
                    eqPanel
                }
                .frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .onChange(of: player.selection, initial: true) { _, source in media.follow(source) }
        .padding(.horizontal, 30)
        .padding(.top, 34)
        .padding(.bottom, 18)
        .frame(width: 888)
        .background {
            ZStack(alignment: .topLeading) {
                ink
                RadialGradient(colors: [Color(red: 0.17, green: 0.12, blue: 0.09), ink.opacity(0)],
                               center: .topLeading, startRadius: 8, endRadius: 510)
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(paper)
        .tint(brass)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "record.circle")
                .font(.system(size: 23, weight: .light))
                .foregroundStyle(brass)
                .frame(width: 38, height: 38)
                .background(brass.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(brass.opacity(0.20)))
                .accessibilityHidden(true)
            Text("Vinyl Tone")
                .font(.system(size: 32, weight: .regular, design: .serif))
                .tracking(-0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { player.toggle() } label: {
                Label(player.enabled ? "Выключить" : "Включить", systemImage: "power")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 130, height: 36)
                    .foregroundStyle(player.enabled ? brass : Color(red: 0.15, green: 0.09, blue: 0.04))
                    .background(player.enabled ? brass.opacity(0.10) : brass, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(brass.opacity(0.35)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("p", modifiers: .command)
            .help(player.enabled ? "Выключить обработку звука" : "Включить обработку звука")
        }
    }

    private var turntable: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Circle().fill(player.state == .active ? brass : muted.opacity(0.50))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(statusTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(player.state == .active ? brass : muted)
                Spacer()
            }

            ZStack {
                Circle()
                    .fill(brass.opacity(player.state == .active ? 0.16 : 0.09))
                    .frame(width: 223, height: 223)
                    .blur(radius: 34)
                TurntableView(engaged: player.enabled, record: RecordView())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)

            Rectangle().fill(rule).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Входной сигнал")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(muted)
                    Spacer()
                    Text(player.level > 0.001 ? "\(Int(20 * log10(player.level))) dB" : "— dB")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(player.level > 0.001 ? brass : muted)
                }
                Meter(level: player.level)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(18)
        .frame(height: 455)
        .background {
            RoundedRectangle(cornerRadius: 19)
                .fill(LinearGradient(colors: [Color(red: 0.125, green: 0.109, blue: 0.099), panel, inset],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(rule))
    }

    private var sourcePanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            section("Источник", symbol: "waveform")
            Menu {
                ForEach(player.sources) { source in
                    Button { player.select(source) } label: {
                        if source.id == player.selection.id { Label(source.name, systemImage: "checkmark") }
                        else { Text(source.name) }
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: player.selection == .system ? "speaker.wave.2" : "macwindow")
                        .font(.system(size: 13))
                        .foregroundStyle(brass)
                    Text(player.selection.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(muted)
                }
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(inset, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(rule))
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel("Источник звука")
            .accessibilityValue(player.selection.name)
        }
        .padding(14)
        .modifier(Panel())
    }

    private var effectPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("Винил", symbol: "record.circle")
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    ForEach(VinylProfile.allCases) { profile in
                        let selected = profile == player.profile
                        Button { player.settings.profile = profile.rawValue } label: {
                            Text(profile.title)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? brass : muted)
                                .frame(maxWidth: .infinity)
                                .frame(height: 27)
                                .background(selected ? brass.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? brass.opacity(0.19) : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(inset, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(rule))
                Text(player.profile.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
            }
            HStack(spacing: 19) {
                adjustment("Окраска", value: $player.settings.amount, range: 0...1, step: 0.01)
                adjustment("Шум пластинки", value: $player.settings.noise, range: 0...1, step: 0.01)
            }
        }
        .padding(14)
        .modifier(Panel())
    }

    private var eqPanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                section("Эквалайзер", symbol: "slider.horizontal.3")
                Spacer()
                Button("Сбросить") { player.resetEqualizer() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(brass)
            }
            HStack(spacing: 16) {
                adjustment("Низкие", value: $player.settings.low, range: -12...12, step: 0.5, hz: "170 Гц")
                adjustment("Средние", value: $player.settings.mid, range: -12...12, step: 0.5, hz: "1,1 кГц")
                adjustment("Высокие", value: $player.settings.high, range: -12...12, step: 0.5, hz: "4,2 кГц")
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(Panel())
    }

    private func section(_ title: String, symbol: String) -> some View {
        Label {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(brass)
                .frame(width: 18)
        }
    }

    private func adjustment(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                            step: Double, hz: String? = nil) -> some View {
        let shown = hz == nil ? "\(Int((value.wrappedValue * 100).rounded()))%" :
            gainText(value.wrappedValue)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(paper)
                Spacer(minLength: 2)
                Text(shown)
                    .monospacedDigit()
                    .foregroundStyle(brass)
            }
            .font(.system(size: 11, weight: .medium))
            .accessibilityHidden(true)
            Slider(value: value, in: range, step: step) { Text(title) }
                .labelsHidden()
                .controlSize(.small)
                .accessibilityValue(shown)
            if let hz {
                Text(hz)
                    .font(.system(size: 10))
                    .foregroundStyle(muted)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func gainText(_ value: Double) -> String {
        let format = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(0...1)).locale(Locale(identifier: "ru_RU"))
        let display = value.formatted(format)
        return (value > 0 ? "+" : "") + display + " дБ"
    }

    private var statusTitle: String {
        switch player.state {
        case .off: "Обработка выключена"
        case .connecting: "Подключение"
        case .waiting: "Ожидание источника"
        case .active: "Обработка включена"
        case .failed: "Ошибка подключения"
        }
    }

    private var mediaPanel: some View {
        let track = media.track
        let title = track?.title ?? ""
        let detail = mediaDetail
        return HStack(spacing: 13) {
            Image(systemName: "music.note")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(brass)
                .frame(width: 38, height: 38)
                .background(brass.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.isEmpty ? "Плеер" : title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(muted)
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 10)
            if let track {
                Text(track.app.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .fixedSize()
            } else if !media.needsPermission.isEmpty {
                mediaAccess
            }
            HStack(spacing: 5) {
                transport(.previous, symbol: "backward.end.fill", label: "Предыдущий трек")
                    .disabled(track?.canGoBack != true)
                transport(.toggle, symbol: track?.playing == true ? "pause.fill" : "play.fill",
                          label: track?.playing == true ? "Пауза" : "Воспроизвести")
                    .disabled(track?.canToggle != true)
                transport(.next, symbol: "forward.end.fill", label: "Следующий трек")
                    .disabled(track?.canGoForward != true)
            }
            .disabled(media.pending)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .modifier(Panel())
    }

    private var mediaDetail: String {
        if let failure = media.failure { return failure }
        if let track = media.track {
            let detail = [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · ")
            if !detail.isEmpty { return detail }
            if track.title.isEmpty { return track.playing ? "Воспроизведение" : "Плеер подключён" }
            return ""
        }
        if media.pending { return "Ожидание разрешения macOS…" }
        if let app = media.needsPermission.first {
            if media.needsPermission.count > 1 { return "Разрешите доступ к плееру." }
            return app == .yandex
                ? "Для Яндекс Музыки включите «Универсальный доступ»."
                : "Разрешите автоматизацию для \(app.title)."
        }
        if let app = media.runningApps.first {
            return app == .yandex
                ? "Откройте окно Яндекс Музыки и запустите трек."
                : "Запустите трек в \(app.title)."
        }
        if player.selection == .system { return "Откройте Apple Music, Spotify или Яндекс Музыку." }
        if let selected = MediaApp(rawValue: player.selection.id) { return "Откройте \(selected.title)." }
        return "Для выбранного источника управление плеером недоступно."
    }

    @ViewBuilder
    private var mediaAccess: some View {
        if let app = media.needsPermission.first, media.needsPermission.count == 1 {
            HStack(spacing: 8) {
                Button("Подключить") { media.requestAccess(app) }
                    .buttonStyle(.bordered)
                    .disabled(media.pending)
                Button { media.openSettings(for: app) } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Открыть настройки разрешения")
                .accessibilityLabel("Открыть настройки разрешения")
            }
            .controlSize(.small)
            .fixedSize()
        } else {
            Menu("Подключить") {
                ForEach(media.needsPermission) { app in
                    Button(app.title) { media.requestAccess(app) }
                }
                Divider()
                ForEach(media.needsPermission) { app in
                    Button("Настройки для \(app.title)…") { media.openSettings(for: app) }
                }
            }
            .controlSize(.small)
            .fixedSize()
            .disabled(media.pending)
        }
    }

    private func transport(_ command: MediaCommand, symbol: String, label: String) -> some View {
        Button {
            media.control(command)
        } label: {
            TransportIcon(symbol: symbol, primary: command == .toggle)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: footerIcon)
                .font(.system(size: 12))
                .foregroundStyle(brass.opacity(0.80))
                .accessibilityHidden(true)
            Text(footerText)
                .font(.system(size: 11))
                .foregroundStyle(muted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 10)
            Button("Доступ к аудио") { player.openAudioPrivacy() }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(brass)
                .help("Открыть настройки доступа к записи системного звука")
        }
        .frame(minHeight: 22)
    }

    private var footerIcon: String {
        if case .failed = player.state { return "exclamationmark.circle" }
        if case .off = player.state { return "lock.shield" }
        return "speaker.wave.2"
    }

    private var footerText: String {
        switch player.state {
        case .off: "При первом включении macOS запросит доступ к системному звуку."
        case .connecting: "Подключение к текущему выходу macOS."
        case .waiting: "Откройте выбранное приложение и запустите воспроизведение."
        case .active:
            player.level > 0.001 ? "Воспроизведение через текущий выход macOS." : "Запустите воспроизведение в выбранном источнике."
        case .failed(let message): message
        }
    }
}

private struct TransportIcon: View {
    let symbol: String
    let primary: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 34, height: 31)
            .foregroundStyle(!enabled ? muted.opacity(0.45) : primary ? ink : brass)
            .background(enabled && primary ? brass : brass.opacity(enabled ? 0.08 : 0.035),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}

private struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(panel, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(rule))
    }
}

private struct Meter: View {
    var level: Double

    var body: some View {
        Canvas { context, size in
            let count = 33
            let width = (size.width - Double(count - 1) * 3) / Double(count)
            let db = 20 * log10(max(0.001, level))
            let active = max(0, Int(((db + 55) / 55 * Double(count)).rounded(.up)))
            for index in 0..<count {
                let bar = CGRect(x: Double(index) * (width + 3), y: 0, width: width, height: size.height)
                let color = index < active ? brass.opacity(0.59 + Double(index) / Double(count) * 0.41) : .white.opacity(0.09)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(color))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct RecordView: View {
    var body: some View {
        Canvas { context, size in
            let d = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func ring(_ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                       width: radius * 2, height: radius * 2))
            }
            let radius = d / 2 - 1
            context.fill(ring(radius), with: .radialGradient(Gradient(colors: [
                Color(red: 0.14, green: 0.135, blue: 0.13),
                Color(red: 0.042, green: 0.044, blue: 0.051),
                Color(red: 0.10, green: 0.10, blue: 0.11)
            ]), center: center, startRadius: 0, endRadius: radius))
            context.fill(ring(radius), with: .conicGradient(Gradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.12),
                .init(color: brass.opacity(0.19), location: 0.20),
                .init(color: .white.opacity(0.11), location: 0.24),
                .init(color: .clear, location: 0.35),
                .init(color: .clear, location: 0.57),
                .init(color: .white.opacity(0.12), location: 0.68),
                .init(color: brass.opacity(0.12), location: 0.73),
                .init(color: .clear, location: 0.84),
                .init(color: .clear, location: 1)
            ]), center: center, angle: .degrees(27)))
            for i in 0..<49 {
                let groove = radius - 4 - Double(i) * 1.79
                let opacity = i.isMultiple(of: 7) ? 0.19 : (i.isMultiple(of: 3) ? 0.095 : 0.047)
                context.stroke(ring(groove), with: .color(.white.opacity(opacity)), lineWidth: 0.48)
            }
            context.stroke(ring(radius), with: .color(.white.opacity(0.16)), lineWidth: 0.9)
            let label = radius * 0.31
            context.fill(ring(label), with: .linearGradient(Gradient(colors: [
                Color(red: 0.97, green: 0.71, blue: 0.42),
                Color(red: 0.82, green: 0.48, blue: 0.25),
                Color(red: 0.67, green: 0.31, blue: 0.16)
            ]), startPoint: CGPoint(x: center.x - label, y: center.y - label),
            endPoint: CGPoint(x: center.x + label, y: center.y + label)))
            context.stroke(ring(label - 4), with: .color(.black.opacity(0.26)), lineWidth: 0.6)
            let labelInk = Color(red: 0.27, green: 0.12, blue: 0.055)
            context.draw(Text("VT").font(.system(size: 18, weight: .semibold, design: .serif))
                .tracking(0.6).foregroundStyle(labelInk), at: CGPoint(x: center.x, y: center.y - 15))
            context.fill(ring(5), with: .color(.black.opacity(0.30)))
            context.fill(ring(2.7), with: .color(ink))
            for y in [13.0, 16.0, 19.0] {
                let width = y == 19 ? 10.0 : 23.0
                let mark = CGRect(x: center.x - width / 2, y: center.y + y, width: width, height: 0.55)
                context.fill(Path(mark), with: .color(labelInk.opacity(0.60)))
            }
        }
    }
}
