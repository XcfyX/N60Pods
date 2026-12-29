import Foundation
import AVFoundation

/// Non-interrupting custom mode-switch prompt sound engine.
/// Uses AVAudioSession `.ambient` + `.mixWithOthers` so playing a chime never pauses background music.
final class N60SoundEngine {
    static let shared = N60SoundEngine()

    private var player: AVAudioPlayer?
    private var lastPlayTime: Date = .distantPast

    private init() {}

    /// Plays a pleasant custom cue for the target mode if enabled.
    func playModeCue(for mode: N60Protocol.MainMode, force: Bool = false) {
        let state = N60SharedState.shared
        guard force || state.customSoundEnabled else { return }

        // Debounce duplicate notifies within 300ms
        let now = Date()
        if !force && now.timeIntervalSince(lastPlayTime) < 0.3 {
            return
        }
        lastPlayTime = now

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])

            let preset = state.customSoundPreset
            if preset == .customFile,
               let fileURL = state.customAudioFileURL,
               FileManager.default.fileExists(atPath: fileURL.path) {
                let p = try AVAudioPlayer(contentsOf: fileURL)
                p.volume = state.customSoundVolume
                p.prepareToPlay()
                p.play()
                player = p
                return
            }

            let wavData = synthesizeCue(preset: preset, mode: mode)
            let p = try AVAudioPlayer(data: wavData)
            p.volume = state.customSoundVolume
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            // Silently ignore audio session contention in background extensions
        }
    }

    /// Briefly interrupts other audio apps (pausing music) for Conversation/Coffee mode.
    func pauseOtherMediaAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true, options: [])
        } catch {}
    }

    /// Notifies previously paused audio apps (Apple Music, NetEase, Spotify, etc.) to resume.
    func resumeOtherMediaAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setActive(false, options: [.notifyOthersOnDeactivation])
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        } catch {}
    }

    /// Imports a user-selected audio file into the shared App Group container.
    func importCustomAudio(from sourceURL: URL) throws -> String {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }
        guard let dir = N60SharedState.shared.sharedContainerURL else {
            throw NSError(domain: "N60SoundEngine", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法访问共享存储目录"])
        }
        let ext = sourceURL.pathExtension.isEmpty ? "wav" : sourceURL.pathExtension
        let destName = "custom_prompt.\(ext)"
        let destURL = dir.appendingPathComponent(destName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destURL)
        N60SharedState.shared.customSoundFileName = destName
        N60SharedState.shared.customSoundPreset = .customFile
        return sourceURL.lastPathComponent
    }

    // MARK: - Pure Swift PCM WAV Synthesizer

    private struct ToneNote {
        let frequency: Double
        let startTime: Double
        let duration: Double
        let amplitude: Double
    }

    private func synthesizeCue(preset: N60SoundPreset, mode: N60Protocol.MainMode) -> Data {
        let notes: [ToneNote]
        switch preset {
        case .airpods, .customFile:
            switch mode {
            case .anc:
                // Warm descending dual-tone (sealed / quiet sensation)
                notes = [
                    ToneNote(frequency: 659.25, startTime: 0.00, duration: 0.14, amplitude: 0.42), // E5
                    ToneNote(frequency: 493.88, startTime: 0.075, duration: 0.24, amplitude: 0.50) // B4
                ]
            case .transparency:
                // Bright ascending dual-tone (open / airy sensation)
                notes = [
                    ToneNote(frequency: 523.25, startTime: 0.00, duration: 0.12, amplitude: 0.40), // C5
                    ToneNote(frequency: 783.99, startTime: 0.07, duration: 0.22, amplitude: 0.50)  // G5
                ]
            case .normal:
                // Clean neutral single resonant chime
                notes = [
                    ToneNote(frequency: 587.33, startTime: 0.00, duration: 0.18, amplitude: 0.45)  // D5
                ]
            }
        case .softChime:
            switch mode {
            case .anc:
                notes = [
                    ToneNote(frequency: 523.25, startTime: 0.00, duration: 0.18, amplitude: 0.35),
                    ToneNote(frequency: 392.00, startTime: 0.09, duration: 0.28, amplitude: 0.42)
                ]
            case .transparency:
                notes = [
                    ToneNote(frequency: 587.33, startTime: 0.00, duration: 0.16, amplitude: 0.35),
                    ToneNote(frequency: 880.00, startTime: 0.09, duration: 0.26, amplitude: 0.42)
                ]
            case .normal:
                notes = [
                    ToneNote(frequency: 440.00, startTime: 0.00, duration: 0.22, amplitude: 0.38)
                ]
            }
        case .minimalClick:
            switch mode {
            case .anc:
                notes = [ToneNote(frequency: 420.0, startTime: 0.00, duration: 0.065, amplitude: 0.45)]
            case .transparency:
                notes = [ToneNote(frequency: 840.0, startTime: 0.00, duration: 0.065, amplitude: 0.45)]
            case .normal:
                notes = [ToneNote(frequency: 600.0, startTime: 0.00, duration: 0.055, amplitude: 0.42)]
            }
        }

        return renderWAV(notes: notes, sampleRate: 44100)
    }

    private func renderWAV(notes: [ToneNote], sampleRate: Int) -> Data {
        let totalDuration = (notes.map { $0.startTime + $0.duration }.max() ?? 0.2) + 0.04
        let sampleCount = Int(totalDuration * Double(sampleRate))
        var samples = [Int16](repeating: 0, count: sampleCount)

        for i in 0..<sampleCount {
            let t = Double(i) / Double(sampleRate)
            var mixed = 0.0
            for note in notes {
                let localT = t - note.startTime
                guard localT >= 0 && localT <= note.duration else { continue }
                let attack = min(1.0, localT / 0.012)
                let decay = exp(-localT / (note.duration * 0.42))
                let env = attack * decay
                // Fundamental + subtle 2nd harmonic for warm glassy AirPods-like timbre
                let wave = sin(2.0 * .pi * note.frequency * localT) * 0.85
                    + sin(2.0 * .pi * note.frequency * 2.0 * localT) * 0.15
                mixed += wave * note.amplitude * env
            }
            let clamped = max(-0.98, min(0.98, mixed))
            samples[i] = Int16(clamped * Double(Int16.max))
        }

        let dataSize = UInt32(sampleCount * 2)
        let chunkSize = UInt32(36) + dataSize
        var wav = Data()
        wav.append(contentsOf: "RIFF".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // PCM
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // Mono
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate * 2).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(2).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(16).littleEndian) { Array($0) })
        wav.append(contentsOf: "data".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        samples.withUnsafeBufferPointer { ptr in
            wav.append(UnsafeBufferPointer(start: ptr.baseAddress, count: ptr.count))
        }
        return wav
    }
}
