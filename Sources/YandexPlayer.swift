import ApplicationServices
import Foundation

struct YandexPlayer {
    private static let linkRole = "AXLink"
    private static let names = ["Player", "Плеер", "Pleyer"]

    private static let pauseLabels = ["Pause", "Пауза", "Үзіліс", "Pauza"]
    private static let playLabels = ["Playback", "Play", "Воспроизведение", "Ойнату", "Ijro"]
    private static let previousLabels = ["Previous song", "Previous track", "Предыдущая песня", "Алдыңғы ән", "Avvalgi tarona"]
    private static let nextLabels = ["Next song", "Next track", "Следующая песня", "Келесі ән", "Keyingi tarona"]
    private let pid: pid_t

    init(pid: pid_t) { self.pid = pid }

    static var hasAccess: Bool { AXIsProcessTrusted() }

    static func requestAccess() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func track() -> NowPlayingTrack? {
        let started = ProcessInfo.processInfo.systemUptime
        guard let region = playerRegion(deadline: started + 0.45) else { return nil }
        let elements = regionElements(region, deadline: started + 0.62)
        guard let toggle = elements.first(where: { $0.command == .toggle }) else { return nil }

        let trackLink = elements.first { $0.role == Self.linkRole && $0.path.contains("/track/") }
        let texts = elements.filter { element in
            element.role == kAXStaticTextRole && !element.name.isEmpty &&
                !Self.names.contains(element.name) && !Self.isTimecode(element.name) &&
                element.name.contains(where: { $0.isLetter || $0.isNumber })
        }
        let title = trackLink.map { $0.textContent.isEmpty ? $0.name : $0.textContent } ?? texts.first?.name ?? ""
        let artistLinks = elements.filter { $0.role == Self.linkRole && $0.path.contains("/artist/") }
        let artists = artistLinks.map { $0.textContent.isEmpty ? $0.name : $0.textContent }.filter { !$0.isEmpty }
        let artist = artists.isEmpty ? texts.first(where: { $0.name != title })?.name ?? "" : artists.joined(separator: ", ")
        return NowPlayingTrack(app: .yandex, title: title, artist: artist, album: "", playing: toggle.playing,
                               canToggle: toggle.enabled, canGoBack: elements.contains { $0.command == .previous && $0.enabled },
                               canGoForward: elements.contains { $0.command == .next && $0.enabled })
    }

    func command(_ command: MediaCommand) -> Bool {
        let started = ProcessInfo.processInfo.systemUptime
        guard let region = playerRegion(deadline: started + 0.45),
              let button = regionElements(region, deadline: started + 0.62)
                .first(where: { $0.command == command && $0.enabled }) else { return false }
        return AXUIElementPerformAction(button.element, kAXPressAction as CFString) == .success
    }

    private func playerRegion(deadline: TimeInterval) -> AXUIElement? {
        guard Self.hasAccess else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.22)
        let windows = Self.attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        var stack = Array(windows.reversed())
        var visited = 0
        while let item = stack.popLast(), visited < 1400, ProcessInfo.processInfo.systemUptime < deadline {
            visited += 1
            let role = Self.attribute(item, kAXRoleAttribute) as? String ?? ""
            if ["AXLandmarkRegion", kAXGroupRole].contains(role), Self.names.contains(Self.label(item)) {
                return item
            }
            if role == kAXHeadingRole, Self.names.contains(Self.label(item)),
               let region = regionAroundHeading(item, deadline: deadline) { return region }
            // The player is rendered after the main content in the desktop window.
            stack.append(contentsOf: Self.children(item))
        }
        return nil
    }

    private func regionAroundHeading(_ heading: AXUIElement, deadline: TimeInterval) -> AXUIElement? {
        var child = heading
        // Some Chromium versions expose the player's heading without its landmark.
        for _ in 0..<5 {
            guard let value = Self.attribute(child, kAXParentAttribute),
                  CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            let parent = value as! AXUIElement
            guard Self.attribute(parent, kAXRoleAttribute) as? String == kAXGroupRole else { return nil }
            let elements = regionElements(parent, deadline: deadline)
            if elements.contains(where: { $0.command == .toggle }),
               elements.contains(where: { $0.command == .previous || $0.command == .next }) {
                return parent
            }
            child = parent
        }
        return nil
    }

    private func regionElements(_ region: AXUIElement, deadline: TimeInterval) -> [Element] {
        var stack = Array(Self.children(region).reversed())
        var elements = [Element]()
        var visited = 0
        while let item = stack.popLast(), visited < 320, ProcessInfo.processInfo.systemUptime < deadline {
            visited += 1
            let role = Self.attribute(item, kAXRoleAttribute) as? String ?? ""
            let name = Self.label(item)
            if role == kAXButtonRole, let command = Self.mediaCommand(for: name) {
                let enabled = (Self.attribute(item, kAXEnabledAttribute) as? Bool) ?? true
                elements.append(Element(element: item, role: role, name: name, command: command,
                                        enabled: enabled, playing: Self.pauseLabels.contains(name)))
            } else if role == kAXStaticTextRole || role == Self.linkRole {
                elements.append(Element(element: item, role: role, name: name, command: nil, enabled: true, playing: false))
            }
            if role != kAXButtonRole && role != kAXStaticTextRole {
                stack.append(contentsOf: Self.children(item).reversed())
            }
        }
        return elements
    }

    private static func isTimecode(_ label: String) -> Bool {
        let parts = label.split(separator: ":")
        return parts.count >= 2 && parts.allSatisfy { $0.allSatisfy(\.isNumber) }
    }

    static func mediaCommand(for label: String) -> MediaCommand? {
        if previousLabels.contains(label) { return .previous }
        if nextLabels.contains(label) { return .next }
        if pauseLabels.contains(label) || playLabels.contains(label) { return .toggle }
        return nil
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func label(_ element: AXUIElement) -> String {
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            if let value = attribute(element, key) as? String, !value.isEmpty {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    private struct Element {
        let element: AXUIElement
        let role: String
        let name: String
        let command: MediaCommand?
        let enabled: Bool
        let playing: Bool

        var path: String { (YandexPlayer.attribute(element, kAXURLAttribute) as? URL)?.path ?? "" }

        var textContent: String {
            YandexPlayer.children(element).compactMap { child in
                guard YandexPlayer.attribute(child, kAXRoleAttribute) as? String == kAXStaticTextRole else { return nil }
                return YandexPlayer.label(child)
            }.joined(separator: " ")
        }
    }
}
