import AVFoundation
import Foundation

enum SoundFiles {
    static var folder: URL { FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds", isDirectory: true) }
    static func url(_ name: String) throws -> URL {
        guard WorkState.validSoundName(name) else { throw AppIssue("지원하지 않는 알람음 파일입니다.") }
        return folder.appendingPathComponent(name)
    }
    static func importFile(_ source: URL) throws -> String {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let audio = try AVAudioFile(forReading: source)
        defer { audio.close() }
        let format = audio.processingFormat
        guard (1...2).contains(format.channelCount), (8000...96000).contains(format.sampleRate), audio.length > 0 else {
            throw AppIssue("8~96 kHz 모노 또는 스테레오 음원을 선택해 주세요.")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "shiftmate-\(UUID().uuidString).caf"
        let target = try url(name)
        let limit = AVAudioFrameCount(format.sampleRate * 29)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else { throw AppIssue("음원을 열 수 없습니다.") }
        do {
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: Int(format.channelCount), AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
            let output = try AVAudioFile(forWriting: target, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            var written: AVAudioFrameCount = 0
            do {
                defer { output.close() }
                while written < limit {
                    buffer.frameLength = 0
                    try audio.read(into: buffer, frameCount: min(buffer.frameCapacity, limit - written))
                    guard buffer.frameLength > 0 else { break }
                    try output.write(from: buffer)
                    written += buffer.frameLength
                }
            }
            guard written > 0 else { throw AppIssue("비어 있는 음원입니다.") }
            let finished = try AVAudioFile(forReading: target)
            defer { finished.close() }
            guard finished.length == AVAudioFramePosition(written) else {
                throw AppIssue("변환된 음원을 확인할 수 없습니다. 저장된 프레임 \(finished.length) / \(written)")
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        return name
    }
    static func restore(_ data: Data, name: String) throws -> String {
        guard data.count <= 16_000_000, WorkState.validSoundName(name) else { throw AppIssue("백업 음원 크기 또는 형식을 확인해 주세요.") }
        let ext = (name as NSString).pathExtension
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        defer { try? FileManager.default.removeItem(at: temp) }
        try data.write(to: temp, options: .atomic)
        return try importFile(temp)
    }
}
