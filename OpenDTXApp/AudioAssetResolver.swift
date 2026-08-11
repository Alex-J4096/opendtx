import AudioToolbox
import CryptoKit
import Foundation

enum AudioAssetError: LocalizedError {
    case unsupportedInput(URL)
    case decodeFailed(URL, Int32)
    case invalidPCM
    case audioToolbox(OSStatus, operation: String)

    var errorDescription: String? {
        switch self {
        case .unsupportedInput(let url):
            "不支持的音频格式：\(url.pathExtension.uppercased())"
        case .decodeFailed(let url, let code):
            "无法解码 OGG 音频 \(url.lastPathComponent)（错误码 \(code)）"
        case .invalidPCM:
            "解码得到的 PCM 数据无效"
        case .audioToolbox(let status, let operation):
            "\(operation) 失败（OSStatus \(status)）"
        }
    }
}

struct DecodedPCM: Sendable {
    let data: Data
    let frameCount: UInt64
    let sampleRate: Double
    let channels: UInt32
}

enum AudioAssetResolver {
    static func playableURL(for sourceURL: URL) throws -> URL {
        let extensionName = sourceURL.pathExtension.lowercased()
        if ["m4a", "mp3", "wav", "aif", "aiff", "caf"].contains(extensionName) {
            return sourceURL
        }

        guard extensionName == "ogg" else {
            throw AudioAssetError.unsupportedInput(sourceURL)
        }

        let cacheDirectory = try makeCacheDirectory()
        let pcmURL = cacheURL(for: sourceURL, in: cacheDirectory)
        if FileManager.default.fileExists(atPath: pcmURL.path) {
            return pcmURL
        }

        // Keep the decoded audio as PCM. Re-encoding an already lossy OGG as AAC
        // can reduce sound quality and adds decode work during gameplay.
        try writeCAF(try decodeOGG(at: sourceURL), to: pcmURL)
        return pcmURL
    }

    private static func makeCacheDirectory() throws -> URL {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DTXAudio", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func cacheURL(for sourceURL: URL, in directory: URL) -> URL {
        let attributes = try? FileManager.default.attributesOfItem(atPath: sourceURL.path)
        let size = (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let identity = "\(sourceURL.standardizedFileURL.path)|\(size)|\(modified)|pcm-caf-v1"
        let digest = SHA256.hash(data: Data(identity.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return directory.appendingPathComponent("\(digest).caf")
    }

    private static func decodeOGG(at url: URL) throws -> DecodedPCM {
        let encodedData = try Data(contentsOf: url, options: [.mappedIfSafe])
        var buffer = ODTXPCMBuffer()
        let result = encodedData.withUnsafeBytes { rawBuffer in
            ODTXDecodeOGG(rawBuffer.baseAddress, rawBuffer.count, &buffer)
        }
        guard result == ODTXAudioDecodeSuccess.rawValue else {
            ODTXFreePCMBuffer(&buffer)
            throw AudioAssetError.decodeFailed(url, result)
        }
        guard let dataPointer = buffer.data, buffer.dataByteCount > 0,
              buffer.channels > 0, buffer.sampleRate > 0, buffer.frameCount > 0 else {
            ODTXFreePCMBuffer(&buffer)
            throw AudioAssetError.invalidPCM
        }

        let data = Data(bytes: dataPointer, count: buffer.dataByteCount)
        let decoded = DecodedPCM(
            data: data,
            frameCount: buffer.frameCount,
            sampleRate: Double(buffer.sampleRate),
            channels: buffer.channels
        )
        ODTXFreePCMBuffer(&buffer)
        return decoded
    }

    private static func writeCAF(_ pcm: DecodedPCM, to url: URL) throws {
        guard pcm.channels <= UInt32.max / 4,
              pcm.frameCount <= UInt64(UInt32.max) else {
            throw AudioAssetError.invalidPCM
        }

        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: pcm.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagsNativeEndian,
            mBytesPerPacket: pcm.channels * 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: pcm.channels * 4,
            mChannelsPerFrame: pcm.channels,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        try? FileManager.default.removeItem(at: url)
        var file: ExtAudioFileRef?
        try checkAudioStatus(
            ExtAudioFileCreateWithURL(
                url as CFURL,
                kAudioFileCAFType,
                &clientFormat,
                nil,
                AudioFileFlags.eraseFile.rawValue,
                &file
            ),
            operation: "创建 CAF 文件"
        )
        guard let file else { throw AudioAssetError.invalidPCM }
        defer { ExtAudioFileDispose(file) }

        try checkAudioStatus(
            ExtAudioFileSetProperty(
                file,
                kExtAudioFileProperty_ClientDataFormat,
                UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
                &clientFormat
            ),
            operation: "设置 CAF PCM 格式"
        )

        let bytesPerFrame = Int(pcm.channels) * MemoryLayout<Float>.size
        let maxFramesPerWrite = UInt64(4096)
        try pcm.data.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else {
                throw AudioAssetError.invalidPCM
            }

            var frameOffset: UInt64 = 0
            while frameOffset < pcm.frameCount {
                let frames = min(maxFramesPerWrite, pcm.frameCount - frameOffset)
                let byteOffset = Int(frameOffset) * bytesPerFrame
                let byteCount = Int(frames) * bytesPerFrame
                var audioBufferList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: pcm.channels,
                        mDataByteSize: UInt32(byteCount),
                        mData: UnsafeMutableRawPointer(mutating: baseAddress.advanced(by: byteOffset))
                    )
                )
                try checkAudioStatus(
                    ExtAudioFileWrite(file, UInt32(frames), &audioBufferList),
                    operation: "写入 CAF PCM 数据"
                )
                frameOffset += frames
            }
        }
    }

    private static func checkAudioStatus(_ status: OSStatus, operation: String) throws {
        guard status == noErr else {
            throw AudioAssetError.audioToolbox(status, operation: operation)
        }
    }
}
