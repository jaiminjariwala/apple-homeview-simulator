import SwiftUI
import UIKit
import Combine
import CoreImage

struct FixturePoint: Codable, Equatable, Hashable {
    var x: Double
    var y: Double
}

struct FixtureMark: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var x: Double
    var y: Double
    var width: Double = 0.06
    var height: Double = 0.06
    var accessoryID: UUID?
    var isOn = true
    var demoChannel: Int?
    var outline: [FixturePoint]?
}

struct SimulatedLight: Identifiable {
    let id: UUID
    let name: String
    let symbol: String
    static let samples: [SimulatedLight] = [
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Ceiling light", symbol: "lightbulb.fill"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Left lamp", symbol: "lamp.table.fill"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Right lamp", symbol: "lamp.table.fill"),
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "Dresser lamp", symbol: "lamp.table.fill")
    ]
}

struct SavedRoom: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var photoFile: String
    var fixtures: [FixtureMark]
    var isDemo: Bool
    var demoScene: String?
    var showOnHomeView: Bool
    var createdAt: Date
    var linkedCount: Int { fixtures.filter { $0.accessoryID != nil }.count }
}

@MainActor
final class RoomStore: ObservableObject {
    @Published private(set) var rooms: [SavedRoom] = []
    @Published var errorMessage: String?
    private let directory: URL
    private let photoCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>(); cache.totalCostLimit = 32 * 1024 * 1024; return cache
    }()
    private var manifest: URL { directory.appendingPathComponent("rooms.json") }

    init() {
        directory = URL.applicationSupportDirectory.appendingPathComponent("HomeViewCompanion", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if ProcessInfo.processInfo.arguments.contains("--reset-ui-test-data") {
                for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                    try FileManager.default.removeItem(at: file)
                }
            }
            if FileManager.default.fileExists(atPath: manifest.path) {
                rooms = try JSONDecoder().decode([SavedRoom].self, from: Data(contentsOf: manifest))
            }
            let testReset = ProcessInfo.processInfo.arguments.contains("--reset-ui-test-data")
            let testBedrooms = ProcessInfo.processInfo.arguments.contains("--ui-test-seed-bedrooms")
            if (!testReset && !UserDefaults.standard.bool(forKey: "sample-bedrooms-added-v1")) || testBedrooms {
                if !rooms.contains(where: { $0.isDemo && $0.demoScene == nil && $0.name == "Bedroom 2" }) {
                    let second = RoomDraft()
                    second.usePhoto(.demoRoom, demo: true)
                    try save(second, name: "Bedroom 2", showOnHomeView: true)
                }
                if !rooms.contains(where: { $0.demoScene == "bedroom-one" }) {
                    let first = RoomDraft()
                    first.useBedroomOne()
                    try save(first, name: "Bedroom 1", showOnHomeView: true)
                }
                if !testReset { UserDefaults.standard.set(true, forKey: "sample-bedrooms-added-v1") }
            }
            if (!testReset && !UserDefaults.standard.bool(forKey: "sample-bathroom-added-v1")) || ProcessInfo.processInfo.arguments.contains("--ui-test-seed-bathroom") {
                if !rooms.contains(where: { $0.demoScene == "bathroom-one" }) {
                    let bathroom = RoomDraft()
                    bathroom.useBathroomOne()
                    try save(bathroom, name: "Bathroom 1", showOnHomeView: true)
                    var ordered = rooms
                    let added = ordered.removeFirst()
                    let lastBedroom = ordered.lastIndex { $0.demoScene == "bedroom-one" || ($0.isDemo && $0.demoScene == nil && $0.name == "Bedroom 2") }
                    ordered.insert(added, at: lastBedroom.map { $0 + 1 } ?? ordered.endIndex)
                    try JSONEncoder().encode(ordered).write(to: manifest, options: .atomic)
                    rooms = ordered
                }
                if !testReset { UserDefaults.standard.set(true, forKey: "sample-bathroom-added-v1") }
            }
        } catch { errorMessage = "Your saved rooms couldn’t be loaded. \(error.localizedDescription)" }
    }

    func image(for room: SavedRoom) -> UIImage? {
        let key = room.photoFile as NSString
        if let cached = photoCache.object(forKey: key) { return cached }
        guard let image = UIImage(contentsOfFile: directory.appendingPathComponent(room.photoFile).path) else { return nil }
        photoCache.setObject(image, forKey: key, cost: (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0))
        return image
    }

    func save(_ draft: RoomDraft, name: String, showOnHomeView: Bool) throws {
        let filename = draft.id.uuidString + ".jpg"
        guard let image = draft.image, let data = image.jpegData(compressionQuality: 0.94) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let room = SavedRoom(id: draft.id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                             photoFile: filename, fixtures: draft.fixtures, isDemo: draft.isDemo, demoScene: draft.demoScene,
                             showOnHomeView: showOnHomeView, createdAt: draft.createdAt)
        var updated = rooms
        if let index = updated.firstIndex(where: { $0.id == room.id }) { updated[index] = room }
        else { updated.insert(room, at: 0) }
        try data.write(to: directory.appendingPathComponent(filename), options: .atomic)
        try JSONEncoder().encode(updated).write(to: manifest, options: .atomic)
        rooms = updated
        photoCache.setObject(image, forKey: filename as NSString, cost: (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0))
    }

    func toggleLight(roomID: UUID, fixtureID: UUID) {
        guard let roomIndex = rooms.firstIndex(where: { $0.id == roomID }),
              let lightIndex = rooms[roomIndex].fixtures.firstIndex(where: { $0.id == fixtureID }) else { return }
        var updated = rooms
        updated[roomIndex].fixtures[lightIndex].isOn.toggle()
        do {
            try JSONEncoder().encode(updated).write(to: manifest, options: .atomic)
            rooms = updated
        } catch { errorMessage = "Couldn’t update the light. Please try again." }
    }

    func setRoomLights(_ roomID: UUID, isOn: Bool) {
        guard let roomIndex = rooms.firstIndex(where: { $0.id == roomID }) else { return }
        var updated = rooms
        for lightIndex in updated[roomIndex].fixtures.indices {
            updated[roomIndex].fixtures[lightIndex].isOn = isOn
        }
        do {
            try JSONEncoder().encode(updated).write(to: manifest, options: .atomic)
            rooms = updated
        } catch { errorMessage = "Couldn’t update room lights. Please try again." }
    }

    func setAllLights(_ isOn: Bool) {
        var updated = rooms
        for roomIndex in updated.indices {
            for lightIndex in updated[roomIndex].fixtures.indices {
                updated[roomIndex].fixtures[lightIndex].isOn = isOn
            }
        }
        do {
            try JSONEncoder().encode(updated).write(to: manifest, options: .atomic)
            rooms = updated
        } catch { errorMessage = "Couldn’t update lights. Please try again." }
    }

    func remove(_ room: SavedRoom) {
        do {
            let updated = rooms.filter { $0.id != room.id }
            try JSONEncoder().encode(updated).write(to: manifest, options: .atomic)
            rooms = updated
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(room.photoFile))
        } catch { errorMessage = "Couldn’t remove this room. Please try again." }
    }
}

@MainActor
final class RoomDraft: ObservableObject {
    let id: UUID
    let createdAt: Date
    @Published var image: UIImage?
    @Published var fixtures: [FixtureMark] = []
    @Published var isDemo = false
    var demoScene: String?
    @Published var selectedAccessory: UUID?
    @Published var message: String?
    @Published var identifying: UUID?
    @Published var name = "Bedroom"
    @Published var showOnHomeView = true
    private var history: [[FixtureMark]] = []
    private var blinkTask: Task<Void, Never>?
    var linkedCount: Int { fixtures.filter { $0.accessoryID != nil }.count }
    var canUndo: Bool { !history.isEmpty }

    init(room: SavedRoom? = nil, image: UIImage? = nil) {
        id = room?.id ?? UUID()
        createdAt = room?.createdAt ?? Date()
        self.image = image
        if let room {
            fixtures = room.fixtures; isDemo = room.isDemo; demoScene = room.demoScene; name = room.name; showOnHomeView = room.showOnHomeView
        }
    }

    func usePhoto(_ photo: UIImage, demo: Bool = false) {
        image = photo
        isDemo = demo
        demoScene = nil
        fixtures = demo ? [
            .init(name: "Ceiling light", x: 0.45, y: 0.10, demoChannel: 0),
            .init(name: "Left bedside lamp", x: 0.033, y: 0.43, demoChannel: 1),
            .init(name: "Right bedside lamp", x: 0.23, y: 0.33, demoChannel: 2),
            .init(name: "Dresser lamp", x: 0.75, y: 0.34, demoChannel: 3)
        ] : []
        history = []
    }

    func useBedroomOne() {
        image = UIImage(contentsOfFile: Bundle.main.url(forResource: "BedroomOne11", withExtension: "png")!.path)!
        isDemo = true
        demoScene = "bedroom-one"
        name = "Bedroom 1"
        fixtures = [
            .init(name: "Hanging light", x: 0.673, y: 0.096, demoChannel: 0),
            .init(name: "Desk lamp", x: 0.367, y: 0.402, demoChannel: 1)
        ]
        history = []
    }

    func useBathroomOne() {
        image = UIImage(contentsOfFile: Bundle.main.url(forResource: "BathroomOneOn", withExtension: "webp")!.path)!
        isDemo = true
        demoScene = "bathroom-one"
        name = "Bathroom 1"
        fixtures = [
            .init(name: "Ceiling light", x: 0.352, y: 0.089, demoChannel: 0),
            .init(name: "Left vanity sconce", x: 0.682, y: 0.336, demoChannel: 1),
            .init(name: "Right vanity sconce", x: 0.945, y: 0.243, demoChannel: 2)
        ]
        history = []
    }

    func addMark(x: Double, y: Double, width: Double = 0.06, height: Double = 0.06, outline: [FixturePoint]? = nil) {
        history.append(fixtures)
        fixtures.append(.init(name: "Light \(fixtures.count + 1)", x: min(1, max(0, x)), y: min(1, max(0, y)),
                              width: min(1, max(0.035, width)), height: min(1, max(0.035, height)), outline: outline))
    }
    func beginMovingMark() { history.append(fixtures) }
    func removeMark(_ id: UUID) { history.append(fixtures); fixtures.removeAll { $0.id == id } }
    func undo() { if let previous = history.popLast() { fixtures = previous } }
    func identify(_ light: SimulatedLight) {
        selectedAccessory = light.id
        identifying = light.id
        message = "Simulated blink · \(light.name)"
        blinkTask?.cancel()
        blinkTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            identifying = nil
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    func map(_ accessoryID: UUID, to fixtureID: UUID) {
        guard let light = SimulatedLight.samples.first(where: { $0.id == accessoryID }),
              fixtures.contains(where: { $0.id == fixtureID }) else { return }
        history.append(fixtures)
        for index in fixtures.indices {
            if fixtures[index].accessoryID == accessoryID { fixtures[index].accessoryID = nil }
            if fixtures[index].id == fixtureID {
                fixtures[index].accessoryID = accessoryID
                fixtures[index].isOn = true
            }
        }
        selectedAccessory = nil
        message = "\(light.name) linked · simulated confirmation"
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    func tapFixture(_ id: UUID) {
        if let selectedAccessory { map(selectedAccessory, to: id) }
        else if let index = fixtures.firstIndex(where: { $0.id == id }) { fixtures[index].isOn.toggle() }
    }
    func setAll(_ isOn: Bool) {
        for index in fixtures.indices { fixtures[index].isOn = isOn }
    }
    func unlink(_ id: UUID) {
        if let index = fixtures.firstIndex(where: { $0.id == id }) { fixtures[index].accessoryID = nil }
    }

    func preparePhoto() async throws {
        guard let image else { throw CocoaError(.fileReadCorruptFile) }
        let normalized = await Task.detached(priority: .userInitiated) {
            let scale = min(1, 2400 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }.value
        self.image = normalized
    }
}

extension UIImage {
    static var demoRoomOff: UIImage {
        UIImage(contentsOfFile: Bundle.main.url(forResource: "DemoRoomOff", withExtension: "webp")!.path)!
    }

    static var demoRoom: UIImage {
        UIImage(contentsOfFile: Bundle.main.url(forResource: "DemoRoomOn", withExtension: "webp")!.path)!
    }
}

extension Color {
    static let companionAccent = Color.orange
    static let companionPaper = Color(.systemGroupedBackground)
}

extension View {
    @ViewBuilder func companionGlass(cornerRadius: CGFloat = 28, clear: Bool = false, tint: Color = .clear) -> some View {
        if #available(iOS 26, *) {
            if clear { self.glassEffect(.clear.tint(tint), in: .rect(cornerRadius: cornerRadius)) }
            else { self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius)) }
        }
        else { self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius)) }
    }
}


enum HomeWallpaperPreset: String, CaseIterable, Identifiable {
    case meadow, sky, stone, glow
    var id: String { rawValue }
    var title: String {
        switch self { case .meadow: "Meadow"; case .sky: "Sky"; case .stone: "Architecture"; case .glow: "Glow" }
    }
}

@MainActor
final class HomeWallpaperStore: ObservableObject {
    @Published private(set) var preset: HomeWallpaperPreset
    @Published private(set) var photo: UIImage?
    @Published private(set) var blurred = false
    @Published private(set) var menuLuminance = 0.6
    private let defaults = UserDefaults.standard
    private let photoURL = URL.applicationSupportDirectory.appendingPathComponent("home-wallpaper.jpg")
    init() {
        preset = HomeWallpaperPreset(rawValue: UserDefaults.standard.string(forKey: "home-wallpaper-preset") ?? "") ?? .meadow
        if UserDefaults.standard.bool(forKey: "home-wallpaper-custom") {
            photo = UIImage(contentsOfFile: photoURL.path)
        }
        blurred = photo != nil && defaults.bool(forKey: "home-wallpaper-blurred")
        updateMenuContrast()
        #if DEBUG
        if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ui-test-wallpaper-tone=") }) {
            let bright = argument.hasSuffix("light")
            let source = CIImage(image: UIImage.demoRoom)!
            let fixture = source.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: bright ? 0.65 : -0.65])
            let photo = UIImage(cgImage: CIContext().createCGImage(fixture, from: fixture.extent)!)
            try? apply(preset: .meadow, image: photo, blurred: ProcessInfo.processInfo.arguments.contains("--ui-test-wallpaper-blurred"))
        }
        #endif
    }
    private func updateMenuContrast() {
        guard let image = photo ?? (preset == .meadow ? UIImage(named: "HomeMeadow") : nil),
              let source = CIImage(image: image) else {
            menuLuminance = preset == .glow ? 0.45 : 0.65
            return
        }
        // Sample the upper-right area after the same centered aspect-fill crop.
        let viewport = UIScreen.main.bounds.size
        let scale = max(viewport.width / source.extent.width, viewport.height / source.extent.height)
        let visibleWidth = viewport.width / scale, visibleHeight = viewport.height / scale
        let crop = CGRect(x: source.extent.midX - visibleWidth / 2, y: source.extent.midY - visibleHeight / 2,
                          width: visibleWidth, height: visibleHeight)
        let region = CGRect(x: crop.minX + crop.width * 0.35, y: crop.minY + crop.height * 0.72,
                            width: crop.width * 0.65, height: crop.height * 0.23)
        let average = source.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: region)])
        var rgba = [UInt8](repeating: 0, count: 4)
        CIContext().render(average, toBitmap: &rgba, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let luminance = (0.2126 * Double(rgba[0]) + 0.7152 * Double(rgba[1]) + 0.0722 * Double(rgba[2])) / 255
        menuLuminance = luminance
    }

    func apply(preset: HomeWallpaperPreset, image: UIImage?, blurred: Bool = false) throws {
        if let image {
            guard let data = image.jpegData(compressionQuality: 0.96) else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.createDirectory(at: photoURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: photoURL, options: .atomic)
        }
        defaults.set(preset.rawValue, forKey: "home-wallpaper-preset")
        defaults.set(image != nil, forKey: "home-wallpaper-custom")
        defaults.set(image != nil && blurred, forKey: "home-wallpaper-blurred")
        self.preset = preset
        photo = image
        self.blurred = image != nil && blurred
        updateMenuContrast()
    }
}
