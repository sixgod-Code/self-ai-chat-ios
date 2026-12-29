import AVFoundation
import Foundation

/// Native iOS 16kHz PCM recorder (with hardware AEC + adaptive VAD + 360ms pre-roll) and 24kHz WAV player.
final class VoiceAudioEngine: NSObject, AVAudioPlayerDelegate {
    private let engine = AVAudioEngine()
    private var audioPlayer: AVAudioPlayer?
    private var playbackContinuation: CheckedContinuation<Void, Never>?
    private var playbackTimer: Timer?

    private let stateLock = NSLock()
    private var isRecording = false
    private var isAutoVAD = true

    // 16kHz mono Int16 recording buffers
    private var preRoll: [Int16] = []
    private let preRollLimit = 5760 // 360ms @ 16kHz
    private var capturedSamples: [Int16] = []
    private var calibrationSamples = 0
    private var calibrationRmsSum: Float = 0
    private var calibrationCount = 0
    private var noiseFloor: Float = 0.015

    private var speechStarted = false
    private var consecutiveVoiceFrames = 0
    private var silenceSamplesAfterSpeech = 0
    private var voicedSamplesCount = 0

    private let maxRecordSamples = 16000 * 28
    private let silenceThresholdSamples = Int(16000 * 1.25)
    private let minVoicedSamples = Int(16000 * 0.30)

    var onLevelUpdate: ((Float) -> Void)?
    var onSpeechAutoCaptured: ((Data) -> Void)?
    var onSpeechStarted: (() -> Void)?

    func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
        )
        try session.setPreferredSampleRate(16000)
        try session.setActive(true, options: [])
    }

    func deactivateAudioSession() {
        stopRecordingInternal(emitWav: false)
        stopPlayback()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func requestMicPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            return await withCheckedContinuation { cont in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    cont.resume(returning: granted)
                }
            }
        }
    }

    func startRecording(autoVAD: Bool) throws {
        stopRecordingInternal(emitWav: false)
        try configureAudioSession()

        stateLock.lock()
        isRecording = true
        isAutoVAD = autoVAD
        preRoll.removeAll(keepingCapacity: true)
        capturedSamples.removeAll(keepingCapacity: true)
        calibrationSamples = 0
        calibrationRmsSum = 0
        calibrationCount = 0
        noiseFloor = 0.015
        speechStarted = !autoVAD
        consecutiveVoiceFrames = 0
        silenceSamplesAfterSpeech = 0
        voicedSamplesCount = 0
        stateLock.unlock()

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 else {
            throw NSError(domain: "VoiceAudioEngine", code: -10, userInfo: [NSLocalizedDescriptionKey: "麦克风采样率不可用"])
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16000,
            channels: 1,
            interleaved: true
        ) else {
            throw NSError(domain: "VoiceAudioEngine", code: -11, userInfo: [NSLocalizedDescriptionKey: "无法创建 16kHz PCM 格式"])
        }

        let converter = AVAudioConverter(from: inputFormat, to: targetFormat)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self = self, let converter = converter else { return }
            self.processInputBuffer(buffer, converter: converter, targetFormat: targetFormat)
        }

        engine.prepare()
        try engine.start()
    }

    func stopRecordingAndGetWav() -> Data? {
        return stopRecordingInternal(emitWav: true)
    }

    func cancelRecording() {
        _ = stopRecordingInternal(emitWav: false)
    }

    @discardableResult
    private func stopRecordingInternal(emitWav: Bool) -> Data? {
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning {
            engine.stop()
        }

        stateLock.lock()
        let wasRec = isRecording
        isRecording = false
        let samples = capturedSamples
        capturedSamples.removeAll(keepingCapacity: false)
        preRoll.removeAll(keepingCapacity: false)
        stateLock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.onLevelUpdate?(0)
        }

        guard wasRec, emitWav, samples.count >= 2400 else { return nil }
        return Self.encodeWav(samples: samples, sampleRate: 16000)
    }

    private func processInputBuffer(
        _ buffer: AVAudioPCMBuffer,
        converter: AVAudioConverter,
        targetFormat: AVAudioFormat
    ) {
        let ratio = 16000.0 / buffer.format.sampleRate
        let outCap = AVAudioFrameCount(max(256, Int(Double(buffer.frameLength) * ratio) + 64))
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else { return }

        var hasProvidedInput = false
        var error: NSError?
        converter.convert(to: outBuf, error: &error) { _, outStatus in
            if hasProvidedInput {
                outStatus.pointee = .noDataNow
                return nil
            }
            hasProvidedInput = true
            outStatus.pointee = .haveData
            return buffer
        }

        let count = Int(outBuf.frameLength)
        guard error == nil, count > 0, let ptr = outBuf.int16ChannelData?[0] else { return }

        var chunk = [Int16](repeating: 0, count: count)
        var sumSq: Float = 0
        for i in 0..<count {
            let s = ptr[i]
            chunk[i] = s
            let f = Float(s) / 32768.0
            sumSq += f * f
        }
        let rms = sqrt(sumSq / Float(count))
        let visualLevel = min(1.0, max(0.0, rms * 6.5))
        DispatchQueue.main.async { [weak self] in
            self?.onLevelUpdate?(visualLevel)
        }

        var autoWavToEmit: Data?
        var notifySpeechStarted = false

        stateLock.lock()
        if !isRecording {
            stateLock.unlock()
            return
        }

        if !isAutoVAD {
            capturedSamples.append(contentsOf: chunk)
            if capturedSamples.count >= maxRecordSamples {
                autoWavToEmit = Self.encodeWav(samples: capturedSamples, sampleRate: 16000)
                isRecording = false
                capturedSamples.removeAll()
            }
            stateLock.unlock()
        } else {
            // 400ms ambient noise calibration
            if !speechStarted && calibrationSamples < 6400 {
                calibrationSamples += count
                calibrationRmsSum += rms
                calibrationCount += 1
                let avg = calibrationRmsSum / Float(max(1, calibrationCount))
                noiseFloor = min(0.055, max(0.008, avg))
                appendPreRoll(chunk)
                stateLock.unlock()
                return
            }

            let voiceThreshold = max(noiseFloor * 2.4, 0.020)
            let isVoice = rms >= voiceThreshold

            if !speechStarted {
                appendPreRoll(chunk)
                if isVoice {
                    consecutiveVoiceFrames += 1
                    if consecutiveVoiceFrames >= 2 {
                        speechStarted = true
                        capturedSamples.append(contentsOf: preRoll)
                        preRoll.removeAll(keepingCapacity: true)
                        voicedSamplesCount = count
                        silenceSamplesAfterSpeech = 0
                        notifySpeechStarted = true
                    }
                } else {
                    consecutiveVoiceFrames = 0
                    // Slowly adapt noise floor while waiting
                    noiseFloor = min(0.055, max(0.008, noiseFloor * 0.96 + rms * 0.04))
                }
                stateLock.unlock()
            } else {
                capturedSamples.append(contentsOf: chunk)
                if isVoice {
                    voicedSamplesCount += count
                    silenceSamplesAfterSpeech = 0
                } else {
                    silenceSamplesAfterSpeech += count
                }

                let reachedSilence = silenceSamplesAfterSpeech >= silenceThresholdSamples
                let reachedMax = capturedSamples.count >= maxRecordSamples
                if reachedSilence || reachedMax {
                    if voicedSamplesCount >= minVoicedSamples {
                        autoWavToEmit = Self.encodeWav(samples: capturedSamples, sampleRate: 16000)
                        isRecording = false
                    } else {
                        // False alarm (short click/cough): reset and keep listening
                        speechStarted = false
                        consecutiveVoiceFrames = 0
                        silenceSamplesAfterSpeech = 0
                        voicedSamplesCount = 0
                        capturedSamples.removeAll(keepingCapacity: true)
                    }
                }
                stateLock.unlock()
            }
        }

        if notifySpeechStarted {
            DispatchQueue.main.async { [weak self] in
                self?.onSpeechStarted?()
            }
        }
        if let wav = autoWavToEmit {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.engine.inputNode.removeTap(onBus: 0)
                if self.engine.isRunning { self.engine.stop() }
                self.onLevelUpdate?(0)
                self.onSpeechAutoCaptured?(wav)
            }
        }
    }

    private func appendPreRoll(_ chunk: [Int16]) {
        preRoll.append(contentsOf: chunk)
        if preRoll.count > preRollLimit {
            preRoll.removeFirst(preRoll.count - preRollLimit)
        }
    }

    // MARK: - Playback

    func playWav(data: Data, volumeBoost: Double) async {
        stopPlayback()
        let boosted = Self.applySoftGainToWav(data, gain: Float(volumeBoost))

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { [weak self] in
                guard let self = self else {
                    cont.resume()
                    return
                }
                do {
                    let player = try AVAudioPlayer(data: boosted)
                    player.delegate = self
                    player.isMeteringEnabled = true
                    player.volume = 1.0
                    player.prepareToPlay()
                    self.audioPlayer = player
                    self.playbackContinuation = cont
                    if !player.play() {
                        self.finishPlayback()
                        return
                    }
                    self.playbackTimer?.invalidate()
                    self.playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
                        guard let self = self, let p = self.audioPlayer, p.isPlaying else { return }
                        p.updateMeters()
                        let power = p.averagePower(forChannel: 0) // -160 .. 0 dB
                        let norm = max(0, min(1, (power + 52) / 52))
                        self.onLevelUpdate?(norm)
                    }
                } catch {
                    cont.resume()
                }
            }
        }
    }

    func stopPlayback() {
        let stopBlock = { [weak self] in
            guard let self = self else { return }
            self.playbackTimer?.invalidate()
            self.playbackTimer = nil
            self.audioPlayer?.stop()
            self.audioPlayer = nil
            self.onLevelUpdate?(0)
            if let cont = self.playbackContinuation {
                self.playbackContinuation = nil
                cont.resume()
            }
        }
        if Thread.isMainThread {
            stopBlock()
        } else {
            DispatchQueue.main.async(execute: stopBlock)
        }
    }

    private func finishPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        audioPlayer = nil
        onLevelUpdate?(0)
        if let cont = playbackContinuation {
            playbackContinuation = nil
            cont.resume()
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finishPlayback()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finishPlayback()
    }

    // MARK: - WAV Helpers

    static func encodeWav(samples: [Int16], sampleRate: Int) -> Data {
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = UInt32(36) + dataSize
        var data = Data(capacity: 44 + Int(dataSize))

        func appendUInt32LE(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendUInt16LE(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        data.append("RIFF".data(using: .ascii)!)
        appendUInt32LE(chunkSize)
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        appendUInt32LE(16)
        appendUInt16LE(1) // PCM
        appendUInt16LE(1) // Mono
        appendUInt32LE(UInt32(sampleRate))
        appendUInt32LE(UInt32(sampleRate * 2))
        appendUInt16LE(2)
        appendUInt16LE(16)
        data.append("data".data(using: .ascii)!)
        appendUInt32LE(dataSize)

        samples.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                data.append(UnsafeBufferPointer(start: UnsafeRawPointer(base).assumingMemoryBound(to: UInt8.self), count: Int(dataSize)))
            }
        }
        return data
    }

    static func applySoftGainToWav(_ wav: Data, gain: Float) -> Data {
        guard wav.count > 44, abs(gain - 1.0) > 0.05 else { return wav }
        var out = wav
        out.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            let sampleCount = (wav.count - 44) / 2
            let ptr = base.advanced(by: 44).assumingMemoryBound(to: Int16.self)
            for i in 0..<sampleCount {
                let f = (Float(ptr[i]) / 32768.0) * gain
                let soft = tanh(f)
                let clamped = max(-1.0, min(1.0, soft))
                ptr[i] = Int16(clamped * 32767.0)
            }
        }
        return out
    }
}
