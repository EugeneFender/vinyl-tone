import Foundation

enum TextKey: String, CaseIterable {
    case localHelp, openMusic, filesChoice, folderChoice, playlistChoice, playlistFolder, playQueue, stopQueue, emptySongs, skippedSongs, readingMusic, playError
    case language
    case languageMenu
    case help
    case helpTitle
    case toggleFullScreen
    case checkForUpdates
    case updateChecking
    case updateAvailable
    case updateAvailableText
    case updateDownload
    case updateLater
    case updateUpToDate
    case updateUpToDateText
    case updateFailed
    case updateFailedText
    case updateOK
    case helpFullScreen
    case helpFullScreenText
    case sound
    case enable
    case disable
    case enableProcessing
    case disableProcessing
    case resetEQ
    case reset
    case inputLevel, meterInput, meterOutput, meterHelp, meterTitle
    case source
    case audioSource
    case systemAudio
    case application
    case vinyl
    case hiFi
    case warm
    case vintage
    case hiFiDetail
    case warmDetail
    case vintageDetail
    case coloration
    case recordNoise
    case equalizer
    case lows
    case mids
    case highs
    case decibel
    case hertz
    case kilohertz
    case processingOff
    case connecting
    case waitingForSource
    case processingOn
    case connectionFailed
    case nowPlaying
    case previousTrack
    case nextTrack
    case pause
    case playPause
    case mediaCommandFailed
    case mediaConnecting
    case mediaWaiting
    case mediaUnavailable
    case mediaPaused
    case mediaSession
    case audioAccess
    case audioAccessHelp
    case firstAccess
    case connectingOutput
    case openAndPlay
    case playingThroughOutput
    case playSelectedSource
    case errorOutputUnavailable
    case errorReadSampleRate
    case errorExcludeSelf
    case errorCreateTap
    case errorOpenTap
    case errorAggregate
    case errorNoOutputChannels
    case errorNoInputChannels
    case errorReadFormat
    case errorUnsupportedFormat
    case errorDSP
    case errorPrepareProcessing
    case errorStartProcessing
    case errorIsolateInput
    case errorWithStatus
    case helpStart
    case helpStart1
    case helpStart2
    case helpStart3
    case helpEffects
    case helpEffectsText
    case helpMedia
    case helpMediaText
    case helpTroubleshoot
    case helpTroubleshootText
    case helpLanguage
    case helpLanguageText
    case appearance
    case skinStudio
    case materialStudio
    case skinGraphite
    case materialGraphite
    case skinPorcelain
    case materialPorcelain
    case skinChrome
    case materialChrome
    case skinWalnut
    case materialWalnut
    case helpAppearance
    case helpAppearanceText
    case eqParametric
    case eqPreset
    case eqCustom
    case eqFlat
    case eqBass
    case eqVocals
    case eqWarm
    case eqAir
    case eqRock
    case eqEdit
    case eqBand
    case eqShape
    case eqBell
    case eqLowShelf
    case eqHighShelf
    case eqBandEnabled
    case eqFrequency
    case eqGain
    case eqQ
    case eqWidthHint
    case eqDone
    case ampTitle
    case ampOpen
    case processing, amp, demo, file
    case ampBypassAction
    case ampInsertAction
    case ampDrive
    case ampSignalChain
    case amp300BDetail
    case ampKT88Detail
    case ampEL84Detail, amp6L6Detail, amp6V6Detail
    case discBlack, discOxblood, discAmber, discJade, discCobalt, discPearl, discOrchid
    case discLagoon, discGlitter, discSplatter, discMarble, discEclipse
    case discSplit, discPicture, discSmoke, discBone, discClear
    case helpAmp
    case roomTitle, roomHelp
    case helpAmpText
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case russian = "ru"
    case english = "en"
    case spanish = "es"
    case simplifiedChinese = "zh-Hans"

    var id: String { rawValue }

    func title(in strings: AppStrings) -> String {
        switch self {
        case .system: strings[.language]
        case .russian: "Русский"
        case .english: "English"
        case .spanish: "Español"
        case .simplifiedChinese: "简体中文"
        }
    }

    func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard self == .system else { return self }
        for identifier in preferredLanguages {
            let language = Locale.Language(identifier: identifier)
            switch language.languageCode?.identifier {
            case "ru": return .russian
            case "en": return .english
            case "es": return .spanish
            case "zh":
                if language.script?.identifier != "Hant" { return .simplifiedChinese }
            default: break
            }
        }
        return .english
    }

    fileprivate var locale: Locale {
        switch self {
        case .system: .current
        case .russian: Locale(identifier: "ru_RU")
        case .english: Locale(identifier: "en_US")
        case .spanish: Locale(identifier: "es_ES")
        case .simplifiedChinese: Locale(identifier: "zh_Hans_CN")
        }
    }
}

struct AppStrings {
    private static let bundles: [AppLanguage: Bundle] = Dictionary(uniqueKeysWithValues:
        AppLanguage.allCases.compactMap { language in
            guard let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
                  let bundle = Bundle(url: url) else { return nil }
            return (language, bundle)
        }
    )

    let locale: Locale
    private let bundle: Bundle

    init(_ choice: AppLanguage) {
        let resolved = choice.resolve()
        locale = choice == .system ? .current : resolved.locale
        bundle = Self.bundles[resolved] ?? Self.bundles[.english] ?? .main
    }

    subscript(_ key: TextKey) -> String {
        bundle.localizedString(forKey: key.rawValue,
                               value: Self.bundles[.english]?.localizedString(forKey: key.rawValue, value: nil, table: nil),
                               table: nil)
    }

    func format(_ key: TextKey, _ arguments: CVarArg...) -> String {
        String(format: self[key], locale: locale, arguments: arguments)
    }

    func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(0...digits)))
    }

    func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.locale(locale).precision(.fractionLength(0)))
    }
}
