import AppKit
import CoreAudio

struct AudioSource: Identifiable, Equatable {
    static let system = AudioSource(id: "system", name: "", pid: nil, bundleID: nil, path: nil)
    let id: String
    let name: String
    let pid: pid_t?
    let bundleID: String?
    let path: String?
}

struct RouteError: Error, Equatable {
    let key: TextKey
    let status: OSStatus?

    init(_ key: TextKey, _ status: OSStatus? = nil) {
        self.key = key
        self.status = status
    }

    func message(in strings: AppStrings) -> String {
        if let status { return strings.format(.errorWithStatus, strings[key], status) }
        return strings[key]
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
            throw RouteError(.errorOutputUnavailable)
        }
        var rate = 0.0
        let rateStatus = read(device, kAudioDevicePropertyNominalSampleRate, into: &rate)
        guard rateStatus == noErr, rate > 0 else {
            throw RouteError(.errorReadSampleRate, rateStatus)
        }
        if source == .system {
            guard let ownProcess = processObject(ProcessInfo.processInfo.processIdentifier) else {
                throw RouteError(.errorExcludeSelf)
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

    func start(_ route: AudioRoute, settings: VinylSettings, disc: DiscSetup) throws {
        stop()
        do {
            let description = route.source == .system
                ? CATapDescription(stereoGlobalTapButExcludeProcesses: route.processes)
                : CATapDescription(stereoMixdownOfProcesses: route.processes)
            description.name = "Vinyl Tone Audio"
            description.isPrivate = true
            description.muteBehavior = .mutedWhenTapped
            try check(AudioHardwareCreateProcessTap(description, &tap), .errorCreateTap)
            guard let tapUID = AudioRoute.string(tap, kAudioTapPropertyUID) else {
                throw RouteError(.errorOpenTap)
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
                      .errorAggregate)
            let outputs = AudioRoute.objects(aggregate, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
            guard !outputs.isEmpty else { throw RouteError(.errorNoOutputChannels) }
            let inputs = AudioRoute.objects(aggregate, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            guard let lastInput = inputs.last else { throw RouteError(.errorNoInputChannels) }
            for stream in outputs + [lastInput] {
                var format = AudioStreamBasicDescription()
                try check(AudioRoute.read(stream, kAudioStreamPropertyVirtualFormat, into: &format),
                          .errorReadFormat)
                guard format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
                      format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else {
                    throw RouteError(.errorUnsupportedFormat)
                }
            }
            // Keep only the tap stream enabled for this IOProc, including on duplex hardware.
            guard let state = vinyl_create(route.rate) else { throw RouteError(.errorDSP) }
            dsp = state
            configureDisc(disc)
            configure(settings)
            try check(vinyl_register(aggregate, state, &ioProc),
                      .errorPrepareProcessing)
            if inputs.count > 1, let ioProc { try disablePhysicalInputs(count: inputs.count, proc: ioProc) }
            try check(AudioDeviceStart(aggregate, ioProc), .errorStartProcessing)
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
                  .errorIsolateInput)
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

    func configureDisc(_ disc: DiscSetup) {
        if let dsp { vinyl_live_disc(dsp, UInt32(disc.speed), UInt32(disc.pickup), Float(disc.wear)) }
    }

    func configure(_ settings: VinylSettings) {
        guard let dsp else { return }
        let bands = settings.bands.map(\.parameters)
        bands.withUnsafeBufferPointer {
            vinyl_configure(dsp, settings.profile, Float(settings.amount), Float(settings.noise),
                            $0.baseAddress, $0.count, settings.tube.signalPath, Float(settings.tube.drive))
        }
    }

    var meters: VinylMeters { dsp.map(vinyl_read_meters) ?? VinylMeters() }

    private func check(_ status: OSStatus, _ message: TextKey) throws {
        if status != noErr { throw RouteError(message, status) }
    }
}
