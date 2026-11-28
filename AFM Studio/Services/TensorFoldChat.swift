import Foundation

/// Prefer the installed CLI only when its capabilities match the downloaded snapshot.
nonisolated enum TensorFoldChat {
    static func reply(path: String, variant: String, prompt: String) async -> String? {
        #if os(macOS)
        return await Task.detached(priority: .userInitiated) {
            let components = variant.components(separatedBy: "|")
            guard components.count == 2 else { return nil as String? }
            let home = FileManager.default.homeDirectoryForCurrentUser
            let locations = [home.appending(path: ".local/bin/tensorfold"),
                             URL(filePath: "/opt/homebrew/bin/tensorfold"), URL(filePath: "/usr/local/bin/tensorfold")]
            guard let binary = locations.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { return nil }
            struct Capabilities: Decodable { let backends: [String]; let families: [String: [String]] }
            do {
                let data = try run(binary, ["capabilities", "--json"])
                let info = try JSONDecoder().decode(Capabilities.self, from: data)
                guard info.backends.contains("metal"), info.families[components[0]]?.contains(components[1]) == true else { return nil }
                let output = try run(binary, ["chat", "--max-tokens", "1024", "--startup-timeout", "90", path, "--", "--no-update-check"], input: Data(prompt.utf8))
                let answer = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                return answer.isEmpty ? nil : answer
            } catch { return nil }
        }.value
        #else
        return nil
        #endif
    }

    #if os(macOS)
    private static func run(_ binary: URL, _ arguments: [String], input: Data = Data()) throws -> Data {
        let process = Process()
        let output = Pipe()
        let stdin = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try input.write(to: stdin, options: [.atomic, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: stdin) }
        let handle = try FileHandle(forReadingFrom: stdin)
        defer { try? handle.close() }
        process.executableURL = binary
        process.arguments = arguments
        process.standardInput = handle
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableRuntimeMismatch) }
        return result
    }
    #endif
}
