import AppKit
import SwiftUI

struct HelpCommands: Commands {
    let language: AppLanguage
    let strings: AppStrings
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(strings[.helpTitle]) { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
                .id(language)
        }
    }
}

// SwiftUI can keep the existing AppKit command labels after an in-app language change.
@MainActor
func refreshLocalizedCommands(using strings: AppStrings) {
    guard let menu = NSApp.mainMenu else { return }
    let languages = AppLanguage.allCases.filter { $0 != .system }.map(AppStrings.init)
    func update(_ items: [NSMenuItem], keys: [TextKey]) {
        for key in keys {
            let knownTitles = languages.map { $0[key] }
            for item in items where knownTitles.contains(item.title) {
                item.title = strings[key]
            }
        }
    }

    let soundTitles = languages.map { $0[.sound] }
    if let sound = menu.items.first(where: { soundTitles.contains($0.title) }) {
        update(sound.submenu?.items ?? [], keys: [.enableProcessing, .disableProcessing, .resetEQ])
    }
    for menuItem in menu.items where !soundTitles.contains(menuItem.title) {
        update(menuItem.submenu?.items ?? [], keys: [.helpTitle, .checkForUpdates, .updateChecking, .filesChoice, .folderChoice, .playlistChoice])
    }
}

struct HelpView: View {
    let strings: AppStrings
    let palette: StudioPalette
    let openAudioPrivacy: () -> Void


    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(strings[.helpTitle])
                            .font(.system(size: 26, design: .serif))
                            .accessibilityAddTraits(.isHeader)
                        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                            Text(verbatim: "v" + version)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(palette.secondary)
                                .textSelection(.enabled)
                        }
                    }
                } icon: {
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(palette.accent)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 9) {
                    heading(.helpStart)
                    ForEach(Array([TextKey.helpStart1, .helpStart2, .helpStart3].enumerated()), id: \.offset) { index, key in
                        Label {
                            Text(strings[key])
                        } icon: {
                            Image(systemName: "\(index + 1).circle")
                                .foregroundStyle(palette.accent)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                topic(.openMusic, .localHelp)
                topic(.helpFullScreen, .helpFullScreenText)
                topic(.meterTitle, .meterHelp)
                topic(.roomTitle, .roomHelp)
                topic(.helpEffects, .helpEffectsText)
                topic(.helpAmp, .helpAmpText)
                topic(.helpMedia, .helpMediaText)
                VStack(alignment: .leading, spacing: 9) {
                    topic(.helpTroubleshoot, .helpTroubleshootText)
                    Button(strings[.audioAccess], action: openAudioPrivacy)
                        .tint(palette.accent)
                }
                topic(.helpAppearance, .helpAppearanceText)
                topic(.helpLanguage, .helpLanguageText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(28)
            .textSelection(.enabled)
        }
        .frame(width: 580, height: 550)
        .background(palette.background)
        .foregroundStyle(palette.text)
    }

    private func heading(_ key: TextKey) -> some View {
        Text(strings[key])
            .font(.system(size: 15, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private func topic(_ title: TextKey, _ detail: TextKey) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            heading(title)
            Text(strings[detail])
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
