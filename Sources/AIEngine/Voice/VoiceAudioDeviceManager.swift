import AVFoundation
import CoreAudio
import Foundation
import ScreenMindCore

/// Discovers macOS microphone devices and binds a user-chosen input device to `AVAudioEngine`.
public enum VoiceAudioDeviceManager {
    public static func listInputDevices() -> [AudioInputDeviceInfo] {
        let defaultUID = defaultInputDeviceUID()
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        return discovery.devices
            .map { device in
                AudioInputDeviceInfo(
                    id: device.uniqueID,
                    name: device.localizedName,
                    isDefault: device.uniqueID == defaultUID
                )
            }
            .sorted { lhs, rhs in
                if lhs.isDefault != rhs.isDefault {
                    return lhs.isDefault
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    public static func defaultInputDeviceUID() -> String? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceUID(for: deviceID)
    }

    public static func coreAudioDeviceID(forUniqueID targetUID: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return nil
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &devices
        ) == noErr else {
            return nil
        }

        for deviceID in devices where hasInputStreams(deviceID) {
            if deviceUID(for: deviceID) == targetUID {
                return deviceID
            }
        }
        return nil
    }

    @discardableResult
    public static func applyPreferredInputDevice(uid: String?, to engine: AVAudioEngine) -> Bool {
        guard let uid, !uid.isEmpty,
              let deviceID = coreAudioDeviceID(forUniqueID: uid),
              let audioUnit = engine.inputNode.audioUnit else {
            return false
        }
        var mutableDeviceID = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &mutableDeviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        if status != noErr {
            AppLogger.ai.warning("Failed setting preferred microphone device \(uid, privacy: .public), OSStatus=\(status)")
            return false
        }
        return true
    }

    /// Computes a smoothed, perceptually scaled audio level in `0...1` from a PCM buffer.
    public static func normalizedAudioLevel(from buffer: AVAudioPCMBuffer) -> Float {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0, let channelData = buffer.floatChannelData else { return 0 }
        let samples = channelData[0]
        var sumSquares: Float = 0
        for i in 0..<frameCount {
            let s = samples[i]
            sumSquares += s * s
        }
        let rms = sqrtf(sumSquares / Float(frameCount))
        guard rms > 0.00001 else { return 0 }
        // Convert dBFS [-50, -6] into responsive [0, 1] range.
        let db = 20 * log10f(rms)
        let normalized = (db + 50.0) / 44.0
        return min(1.0, max(0.0, normalized))
    }

    private static func hasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        return status == noErr && size > 0
    }

    private static func deviceUID(for deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfUID: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfUID)
        guard status == noErr, let uid = cfUID?.takeRetainedValue() else { return nil }
        return uid as String
    }
}

/// Nonisolated factories for ObjC background-queue callbacks (`AVAudioNode.installTap`,
/// `SFSpeechRecognizer.recognitionTask`, `SFSpeechRecognizer.requestAuthorization`) so Swift 6
/// never attaches `@MainActor` runtime isolation checks (`_dispatch_assert_queue_fail`) to
/// closures invoked on `AVFAudio`'s `RealtimeMessenger.mServiceQueue` or Speech queues.
public enum VoiceAudioTapFactory {
    public static func makeLevelTapBlock(
        onLevel: @escaping @Sendable (Float) -> Void
    ) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            let sampleLevel = VoiceAudioDeviceManager.normalizedAudioLevel(from: buffer)
            onLevel(sampleLevel)
        }
    }
}

/// Thread-safe holder so `@MainActor` `MicrophoneLevelMonitor.deinit` can always stop an active engine cleanly.
private final class MicMonitorResourceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var audioEngine: AVAudioEngine?
    private var startTask: Task<Void, Never>?

    func setEngine(_ engine: AVAudioEngine?) {
        lock.lock()
        audioEngine = engine
        lock.unlock()
    }

    func setStartTask(_ task: Task<Void, Never>?) {
        lock.lock()
        startTask = task
        lock.unlock()
    }

    func hasStartTask() -> Bool {
        lock.lock()
        let active = startTask != nil
        lock.unlock()
        return active
    }

    func stopEngineOnly() {
        lock.lock()
        let engine = audioEngine
        audioEngine = nil
        lock.unlock()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    func stopAll() {
        lock.lock()
        let task = startTask
        startTask = nil
        let engine = audioEngine
        audioEngine = nil
        lock.unlock()
        task?.cancel()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }
}

/// Lightweight live microphone level monitor used in Preferences → Voice Input for testing mic pickup.
@MainActor
public final class MicrophoneLevelMonitor: ObservableObject {
    @Published public private(set) var isMonitoring: Bool = false
    @Published public private(set) var level: Float = 0
    @Published public private(set) var errorMessage: String?

    private let resources = MicMonitorResourceBox()
    private var monitorGeneration: UInt64 = 0
    private let permissionRequester: @Sendable () async -> Bool

    public init(permissionRequester: (@Sendable () async -> Bool)? = nil) {
        self.permissionRequester = permissionRequester ?? Self.defaultRequestMicrophonePermission
    }

    deinit {
        resources.stopAll()
    }

    public var isStarting: Bool {
        resources.hasStartTask()
    }

    public func toggle(preferredDeviceUID: String?) {
        if isMonitoring || resources.hasStartTask() {
            stop()
        } else {
            monitorGeneration &+= 1
            let runGen = monitorGeneration
            let task = Task<Void, Never> { [weak self] in
                guard let self else { return }
                await self.startInternal(preferredDeviceUID: preferredDeviceUID, runGen: runGen)
            }
            resources.setStartTask(task)
        }
    }

    public func start(preferredDeviceUID: String?) async {
        resources.stopAll()
        monitorGeneration &+= 1
        let runGen = monitorGeneration
        await startInternal(preferredDeviceUID: preferredDeviceUID, runGen: runGen)
    }

    private func startInternal(preferredDeviceUID: String?, runGen: UInt64) async {
        resources.stopEngineOnly()
        isMonitoring = false
        level = 0
        errorMessage = nil

        guard monitorGeneration == runGen, !Task.isCancelled else {
            if monitorGeneration == runGen {
                resources.setStartTask(nil)
            }
            return
        }

        let granted = await permissionRequester()
        guard monitorGeneration == runGen, !Task.isCancelled else {
            if monitorGeneration == runGen {
                resources.setStartTask(nil)
            }
            return
        }
        guard granted else {
            resources.setStartTask(nil)
            errorMessage = ScreenMindError.permissionDenied(.microphone).localizedDescription
            return
        }

        let engine = AVAudioEngine()
        VoiceAudioDeviceManager.applyPreferredInputDevice(uid: preferredDeviceUID, to: engine)

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            resources.setStartTask(nil)
            errorMessage = "当前麦克风未就绪，请检查音频输入设备。"
            return
        }

        let tapBlock = VoiceAudioTapFactory.makeLevelTapBlock { [weak self] sampleLevel in
            Task { @MainActor [weak self] in
                guard let self, self.isMonitoring, self.monitorGeneration == runGen else { return }
                self.level = self.level * 0.45 + sampleLevel * 0.55
            }
        }
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: tapBlock)

        do {
            engine.prepare()
            try engine.start()
            guard monitorGeneration == runGen, !Task.isCancelled else {
                inputNode.removeTap(onBus: 0)
                engine.stop()
                if monitorGeneration == runGen {
                    resources.setStartTask(nil)
                }
                return
            }
            resources.setEngine(engine)
            self.isMonitoring = true
            resources.setStartTask(nil)
        } catch {
            inputNode.removeTap(onBus: 0)
            resources.setStartTask(nil)
            errorMessage = "启动麦克风测试失败：\(error.localizedDescription)"
        }
    }

    public func stop() {
        monitorGeneration &+= 1
        resources.stopAll()
        isMonitoring = false
        level = 0
    }

    private static func defaultRequestMicrophonePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}
