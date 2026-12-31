import Foundation

enum ConversionError: LocalizedError {
    case unsupportedConversion(from: FileFormat, to: FileFormat)
    case unreadableSource(String)
    case encodingFailed(String)
    case missingExternalTool(tool: String, hint: String)
    case processFailed(command: String, message: String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedConversion(from, to):
            return "\(from.rawValue) → \(to.rawValue) dönüşümü desteklenmiyor."
        case let .unreadableSource(detail):
            return "Kaynak dosya okunamadı: \(detail)"
        case let .encodingFailed(detail):
            return "Dönüştürme başarısız: \(detail)"
        case let .missingExternalTool(tool, hint):
            return "\(tool) bulunamadı. \(hint)"
        case let .processFailed(_, message):
            return message.isEmpty ? "Alt işlem beklenmedik şekilde sonlandı." : message
        }
    }
}

struct ExternalTools {
    private static let searchPaths = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin"
    ]

    static func locate(_ binary: String) -> String? {
        for dir in searchPaths {
            let full = "\(dir)/\(binary)"
            if FileManager.default.isExecutableFile(atPath: full) {
                return full
            }
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let full = "\(dir)/\(binary)"
                if FileManager.default.isExecutableFile(atPath: full) {
                    return full
                }
            }
        }
        return nil
    }

    static var ffmpegPath: String? { locate("ffmpeg") }
    static var cwebpPath: String? { locate("cwebp") }
    static var avifencPath: String? { locate("avifenc") }

    static var isFFmpegInstalled: Bool { ffmpegPath != nil }
}

enum ProcessRunner {
    @discardableResult
    static func run(executable: String, arguments: [String]) async throws -> (stdout: String, stderr: String) {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let lock = NSLock()
            var outData = Data()
            var errData = Data()

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty {
                    lock.lock()
                    outData.append(chunk)
                    lock.unlock()
                }
            }

            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty {
                    lock.lock()
                    errData.append(chunk)
                    lock.unlock()
                }
            }

            process.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil

                let remainingOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                let remainingErr = errPipe.fileHandleForReading.readDataToEndOfFile()

                lock.lock()
                outData.append(remainingOut)
                errData.append(remainingErr)
                let finalOut = String(data: outData, encoding: .utf8) ?? ""
                let finalErr = String(data: errData, encoding: .utf8) ?? ""
                lock.unlock()

                if proc.terminationStatus == 0 {
                    continuation.resume(returning: (finalOut, finalErr))
                } else {
                    let trimmed = finalErr.trimmingCharacters(in: .whitespacesAndNewlines)
                    let lastLine = trimmed.components(separatedBy: .newlines).last ?? trimmed
                    continuation.resume(
                        throwing: ConversionError.processFailed(
                            command: executable,
                            message: lastLine
                        )
                    )
                }
            }

            do {
                try process.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}
