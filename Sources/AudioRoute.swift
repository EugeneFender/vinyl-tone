import AppKit
import CoreAudio

struct AudioSource: Identifiable, Equatable {
    static let system = AudioSource(id: "system", name: "Системный звук", pid: nil, bundleID: nil, path: nil)
    let id: String
    let name: String
    let pid: pid_t?
    let bundleID: String?
    let path: String?
}

struct VinylSettings {
    var profile: Int32 = 0
    var amount: Double = 0.65
    var noise: Double = 0.28
    var low: Double = 0
    var mid: Double = 0
    var high: Double = 0
}

struct RouteError: LocalizedError {
    let errorDescription: String?
    init(_ message: String, _ status: OSStatus? = nil) {
        errorDescription = status.map { "\(message) (Core Audio: \($0))." } ?? message
    }
}

struct AudioRoute: Equatable {
    let device: AudioObjectID
    let uid: String
    let rate: Double
    let processes: [AudioObjectID]
    let source: AudioSource

    static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        into value: inout T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> OSStatus {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!)
        }
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?
        let status = read(object, selector, into: &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static func processObject(_ pid: pid_t) -> AudioObjectID? {
        var object = kAudioObjectUnknown
        var pid = pid
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(systemObject, &address, UInt32(MemoryLayout<pid_t>.size),
                                                &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioObjectID>.stride
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        let status = objects.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, buffer.baseAddress!)
        }
        return status == noErr ? Array(objects.prefix(Int(size) / stride)) : []
    }

    static func resolve(_ source: AudioSource) throws -> AudioRoute? {
        var device = kAudioObjectUnknown
        let deviceStatus = read(systemObject, kAudioHardwarePropertyDefaultOutputDevice, into: &device)
        guard deviceStatus == noErr, device != kAudioObjectUnknown,
              let uid = string(device, kAudioDevicePropertyDeviceUID) else {
            throw RouteError("Устройство вывода недоступно. Проверьте настройки звука.")
        }
        var rate = 0.0
        let rateStatus = read(device, kAudioDevicePropertyNominalSampleRate, into: &rate)
        guard rateStatus == noErr, rate > 0 else {
            throw RouteError("Не удалось получить частоту устройства вывода", rateStatus)
        }
        if source == .system {
            guard let ownProcess = processObject(ProcessInfo.processInfo.processIdentifier) else {
                throw RouteError("Core Audio не смог исключить Vinyl Tone из системного захвата.")
            }
            return AudioRoute(device: device, uid: uid, rate: rate, processes: [ownProcess], source: source)
        }

        var matches = Set<AudioObjectID>()
        if let pid = source.pid, let direct = processObject(pid) { matches.insert(direct) }
        for object in objects(systemObject, kAudioHardwarePropertyProcessObjectList) where !matches.contains(object) {
            var pid: pid_t = 0
            guard read(object, kAudioProcessPropertyPID, into: &pid) == noErr, pid > 0 else { continue }
            if let id = source.bundleID, string(object, kAudioProcessPropertyBundleID) == id {
                matches.insert(object)
            } else if let path = source.path {
                var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
                let size = buffer.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
                if size > 0, String(cString: buffer).hasPrefix(path + "/") { matches.insert(object) }
            }
        }
        if matches.isEmpty { return nil }
        return AudioRoute(device: device, uid: uid, rate: rate, processes: matches.sorted(), source: source)
    }
}

// Player confines this engine to its serial audio queue.
final class AudioEngine: @unchecked Sendable {
    private var tap = kAudioObjectUnknown
    private var aggregate = kAudioObjectUnknown
    private var ioProc: AudioDeviceIOProcID?
    private var dsp: OpaquePointer?
    private(set) var route: AudioRoute?

    func start(_ route: AudioRoute, settings: VinylSettings) throws {
        stop()
        do {
            let description = route.source == .system
                ? CATapDescription(stereoGlobalTapButExcludeProcesses: route.processes)
                : CATapDescription(stereoMixdownOfProcesses: route.processes)
            description.name = "Vinyl Tone Audio"
            description.isPrivate = true
            description.muteBehavior = .mutedWhenTapped
            try check(AudioHardwareCreateProcessTap(description, &tap), "Не удалось подключиться к источнику звука")
            guard let tapUID = AudioRoute.string(tap, kAudioTapPropertyUID) else {
                throw RouteError("Не удалось открыть канал системного звука.")
            }
            let composition: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Vinyl Tone",
                kAudioAggregateDeviceUIDKey: "com.vinyltone.route.\(UUID().uuidString)",
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceMainSubDeviceKey: route.uid,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: route.uid]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]]
            ]
            try check(AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregate),
                      "Не удалось соединить источник с устройством вывода")
            let outputs = AudioRoute.objects(aggregate, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
            guard !outputs.isEmpty else { throw RouteError("Устройство вывода не предоставляет аудиоканалы.") }
            let inputs = AudioRoute.objects(aggregate, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            guard let lastInput = inputs.last else { throw RouteError("Канал системного звука недоступен.") }
            for stream in outputs + [lastInput] {
                var format = AudioStreamBasicDescription()
                try check(AudioRoute.read(stream, kAudioStreamPropertyVirtualFormat, into: &format),
                          "Не удалось прочитать формат звука")
                guard format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
                      format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else {
                    throw RouteError("Устройство вывода использует неподдерживаемый формат звука.")
                }
            }
            // Keep only the tap stream enabled for this IOProc, including on duplex hardware.
            guard let state = vinyl_create(route.rate) else { throw RouteError("Не удалось запустить звуковой фильтр.") }
            dsp = state
            configure(settings)
            try check(vinyl_register(aggregate, state, &ioProc),
                      "Не удалось подготовить обработку звука")
            if inputs.count > 1, let ioProc { try disablePhysicalInputs(count: inputs.count, proc: ioProc) }
            try check(AudioDeviceStart(aggregate, ioProc), "Не удалось запустить обработку звука")
            self.route = route
        } catch {
            stop()
            throw error
        }
    }

    private func disablePhysicalInputs(count: Int, proc: AudioDeviceIOProcID) throws {
        let streams = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        let bytes = streams + count * MemoryLayout<UInt32>.stride
        let storage = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { storage.deallocate() }
        storage.initializeMemory(as: UInt8.self, repeating: 0, count: bytes)
        let usage = storage.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        usage.pointee.mIOProc = unsafeBitCast(proc, to: UnsafeMutableRawPointer.self)
        usage.pointee.mNumberStreams = UInt32(count)
        storage.storeBytes(of: UInt32(1), toByteOffset: bytes - MemoryLayout<UInt32>.stride, as: UInt32.self)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIOProcStreamUsage,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectSetPropertyData(aggregate, &address, 0, nil, UInt32(bytes), storage),
                  "Не удалось изолировать системный звук от входов устройства")
    }

    func stop() {
        if let ioProc {
            AudioDeviceStop(aggregate, ioProc)
            AudioDeviceDestroyIOProcID(aggregate, ioProc)
            self.ioProc = nil
        }
        if aggregate != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = kAudioObjectUnknown
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = kAudioObjectUnknown
        }
        if let dsp {
            vinyl_destroy(dsp)
            self.dsp = nil
        }
        route = nil
    }

    func configure(_ settings: VinylSettings) {
        guard let dsp else { return }
        vinyl_configure(dsp, settings.profile, Float(settings.amount), Float(settings.noise),
                        Float(settings.low), Float(settings.mid), Float(settings.high))
    }

    var level: Float { dsp.map(vinyl_level) ?? 0 }

    private func check(_ status: OSStatus, _ message: String) throws {
        if status != noErr { throw RouteError(message, status) }
    }
}
