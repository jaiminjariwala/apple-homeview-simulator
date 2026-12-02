import AppKit
import CoreImage
import Foundation

actor RoomPhotoPipeline {
    static let shared = RoomPhotoPipeline()

    private let support = URL.applicationSupportDirectory.appending(path: "HomeViewPreview")

    nonisolated static func outputDirectory(for source: URL) -> URL {
        source.deletingPathExtension().appendingPathExtension("lighting-v3")
    }

    func prepare(_ source: URL) throws -> URL {
        let output = Self.outputDirectory(for: source)
        if FileManager.default.fileExists(atPath: output.appending(path: "manifest.json").path) {
            return output
        }

        #if arch(arm64)
        guard #available(macOS 26, *) else {
            throw ProcessingError("Local lighting needs macOS 26 or later.")
        }
        let detector = try environment("RoomModels", packages: [
            "transformers==4.57.6", "torch", "torchvision", "opencv-python-headless<6"
        ])
        let editor = try environment("RoomRelighting", packages: ["mflux==0.24.0"])
        guard let script = Bundle.module.url(forResource: "room_photo_pipeline", withExtension: "py",
                                             subdirectory: "Resources") else {
            throw ProcessingError("The room photo processor is missing from this build.")
        }
        try run(detector.appending(path: "bin/python"), arguments: [
            "-u", script.path, source.path, output.path,
            editor.appending(path: "bin/mflux-generate-flux2-edit").path
        ])
        return output
        #else
        throw ProcessingError("Local lighting needs a Mac with Apple silicon.")
        #endif
    }

    private func environment(_ name: String, packages: [String]) throws -> URL {
        let directory = support.appending(path: name)
        let python = directory.appending(path: "bin/python")
        let ready = directory.appending(path: "room-photo-runtime-v1")
        if FileManager.default.isExecutableFile(atPath: python.path),
           FileManager.default.fileExists(atPath: ready.path) {
            return directory
        }
        let candidates = [
            "/opt/homebrew/bin/python3.13", "/usr/local/bin/python3.13"
        ]
        guard let systemPython = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw ProcessingError("Install Python 3.13 to enable local room photo processing.")
        }
        try run(URL(fileURLWithPath: systemPython), arguments: ["-m", "venv", directory.path])
        try run(python, arguments: ["-m", "pip", "--disable-pip-version-check", "install"] + packages)
        try Data().write(to: ready, options: .atomic)
        return directory
    }

    private func run(_ executable: URL, arguments: [String]) throws {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = executable
        task.arguments = arguments
        task.standardOutput = pipe
        task.standardError = pipe
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        task.environment = environment
        try task.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let log = String(decoding: output, as: UTF8.self)
            if let message = log.split(separator: "\n").last(where: { $0.hasPrefix("RuntimeError: ") }),
               message.hasPrefix("RuntimeError: No fixtures") || message.hasPrefix("RuntimeError: The generated image") {
                throw ProcessingError(String(message.dropFirst("RuntimeError: ".count)))
            }
            NSLog("Room photo processing failed: %@", String(log.suffix(3000)))
            throw ProcessingError("Couldn’t process the room lighting. Check your connection and retry.")
        }
    }

    struct ProcessingError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}

struct RoomLightingPreview {
    struct Fixture: Decodable {
        let name: String
        let x, y, width, height: Double
    }

    private struct Manifest: Decodable {
        let sourceOn: Bool
        let fixtures: [Fixture]
    }

    private static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!
    ])

    let sourceOn: Bool
    let fixtures: [Fixture]
    private let on: CIImage
    private let off: CIImage
    private let masks: [CIImage]

    init(directory: URL) throws {
        let manifest = try JSONDecoder().decode(
            Manifest.self, from: Data(contentsOf: directory.appending(path: "manifest.json"))
        )
        let invalid = RoomPhotoPipeline.ProcessingError("The processed room images could not be opened.")
        guard let on = CIImage(contentsOf: directory.appending(path: "on.jpg")),
              let off = CIImage(contentsOf: directory.appending(path: "off.jpg")),
              !manifest.fixtures.isEmpty else { throw invalid }
        self.on = on
        self.off = off
        self.sourceOn = manifest.sourceOn
        self.fixtures = manifest.fixtures
        self.masks = try fixtures.indices.map { index in
            guard let mask = CIImage(contentsOf: directory.appending(path: "mask-\(index).png"),
                                     options: [.colorSpace: NSNull()]) else { throw invalid }
            return mask
        }
    }

    func image(lights: [Bool]) -> NSImage? {
        let activeMasks = zip(lights, masks).compactMap { $0.0 ? $0.1 : nil }
        let image: CIImage
        if activeMasks.count == masks.count {
            image = on
        } else if let first = activeMasks.first {
            let mask = activeMasks.dropFirst().reduce(first) { combined, next in
                next.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: combined])
            }
            image = on.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: off,
                kCIInputMaskImageKey: mask
            ])
        } else {
            image = off
        }
        guard let pixels = Self.context.createCGImage(image, from: on.extent) else { return nil }
        return NSImage(cgImage: pixels, size: on.extent.size)
    }
}
