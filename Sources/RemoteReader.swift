import Foundation

/// Streams readings from a Windows machine over one long-lived SSH connection.
/// Nothing is installed there: a small read-only PowerShell loop runs for as long as the connection does.
final class RemoteReader {
    private let process = Process()
    private let output = Pipe()
    /// Touched only from the pipe's serial read handler.
    private var buffer = Data()

    /// Both callbacks arrive on background queues.
    func start(host: String, onMessage: @escaping (RemoteMessage) -> Void, onExit: @escaping () -> Void) throws {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = Self.arguments(host: host)
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            self?.consume(data).compactMap(RemoteMessage.parse).forEach(onMessage)
        }
        process.terminationHandler = { process in
            NSLog("UsageBar: remote connection ended (ssh status \(process.terminationStatus))")
            onExit()
        }
        try process.run()
    }

    func stop() {
        output.fileHandleForReading.readabilityHandler = nil
        process.terminationHandler = nil
        if process.isRunning { process.terminate() }
    }

    /// Adds data to the buffer and returns the lines completed by it.
    private func consume(_ data: Data) -> [String] {
        let pieces = (buffer + data).split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        let rest = Data(pieces.last ?? Data())
        buffer = rest.count > Config.remoteMaxLineBytes ? Data() : rest
        return pieces.dropLast().map { String(decoding: $0, as: UTF8.self) }
    }

    private static func arguments(host: String) -> [String] {
        [
            "-T",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=8",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=2",
            "--", host,
            RemoteScript.command,
        ]
    }
}
