import AVFoundation
import Foundation

func verifyImportedSound() throws {
    let manager = FileManager.default
    let source = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("wav")
    defer { try? manager.removeItem(at: source) }
    let rate = 16000.0, frames = AVAudioFrameCount(31 * 16000)
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    do {
        let input = try AVAudioFile(forWriting: source, settings: format.settings)
        let tone = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        tone.frameLength = frames
        for i in 0..<Int(frames) {
            tone.floatChannelData![0][i] = 0.25 * sin(Float(i) * 2 * .pi * 440 / Float(rate))
        }
        try input.write(from: tone)
        input.close()
    }
    let sourceFrames = try AVAudioFile(forReading: source).length
    guard sourceFrames == AVAudioFramePosition(frames) else { throw AppIssue("WAV fixture frames: \(sourceFrames)") }
    let file = try SoundFiles.url(SoundFiles.importFile(source))
    defer { try? manager.removeItem(at: file) }
    let audio = try AVAudioFile(forReading: file)
    guard file.pathExtension == "caf", audio.length == 29 * 16000, audio.fileFormat.sampleRate == rate else {
        throw AppIssue("Import mismatch: ext=\(file.pathExtension) frames=\(audio.length) rate=\(audio.fileFormat.sampleRate) expected=\(29 * 16000)")
    }
    let sample = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 1024)!
    try audio.read(into: sample, frameCount: 1024)
    let peak = (0..<Int(sample.frameLength)).map { abs(sample.floatChannelData![0][$0]) }.max() ?? 0
    guard (0.24...0.26).contains(peak) else { throw AppIssue("Imported sound lost its signal") }
    let restored = try SoundFiles.url(SoundFiles.restore(Data(contentsOf: file), name: file.lastPathComponent))
    defer { try? manager.removeItem(at: restored) }
    guard try AVAudioFile(forReading: restored).length == audio.length else { throw AppIssue("Backup sound restoration failed") }
    print("PASS AVFoundation audio: 31 s WAV -> 29 s PCM CAF, nonzero signal and restored audio verified")
}
try verifyImportedSound()
