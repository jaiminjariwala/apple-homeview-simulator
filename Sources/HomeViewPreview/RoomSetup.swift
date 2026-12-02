import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum RoomTemplate: String, CaseIterable, Codable {
    case bedroom = "Bedroom", bathroom = "Bathroom", kitchen = "Kitchen", livingRoom = "Living Room"

    static let galleryCases: [Self] = [.bedroom, .bathroom]

    var symbol: String {
        switch self {
        case .bedroom: "lamp.ceiling"
        case .bathroom: "lightbulb.2"
        case .kitchen: "lamp.ceiling"
        case .livingRoom: "lamp.table"
        }
    }
}

struct RoomTile: Codable, Identifiable {
    let id: UUID
    let template: RoomTemplate
    let page: Int
    let slot: Int
    var name: String

    var displayName: String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? template.rawValue : title
    }

    var symbol: String {
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter }).joined(separator: " ")
        let label = " " + words + " "
        let matches = RoomTemplate.allCases.filter { label.contains(" " + $0.rawValue.lowercased() + " ") }
        return (matches.count == 1 ? matches[0] : template).symbol
    }

    var center: CGPoint { RoomDashboardLayout.center(of: slot) }
}

final class RoomDashboardLayout: ObservableObject {
    private struct SavedLayout: Codable {
        var rooms: [RoomTile] = []
        var hiddenWidgets: Set<String> = []
    }

    private static let defaultsKey = "HomeViewPreview.roomDashboardLayout.v1"
    @Published private var layout: SavedLayout

    init() {
        let data = UserDefaults.standard.data(forKey: Self.defaultsKey)
        layout = data.flatMap { try? JSONDecoder().decode(SavedLayout.self, from: $0) } ?? SavedLayout()
    }

    var rooms: [RoomTile] { layout.rooms }
    var pageCount: Int { max(2, (rooms.map(\.page).max() ?? 0) + 1) }

    func isVisible(_ widget: CanvasWidget) -> Bool { !layout.hiddenWidgets.contains(widget.rawValue) }

    func remove(_ widget: CanvasWidget) {
        layout.hiddenWidgets.insert(widget.rawValue)
        save()
    }

    func remove(_ room: RoomTile) {
        layout.rooms.removeAll { $0.id == room.id }
        save()
    }

    func rename(_ room: RoomTile, to name: String) {
        guard let index = layout.rooms.firstIndex(where: { $0.id == room.id }) else { return }
        layout.rooms[index].name = String(name.prefix(40))
        save()
    }

    func add(_ template: RoomTemplate, on preferredPage: Int, near position: CGPoint) -> RoomTile {
        let pages = [preferredPage] + (0..<pageCount).filter { $0 != preferredPage }
        for page in pages {
            let reserved = CanvasWidget.allCases.filter { $0.page == page && isVisible($0) }
            let roomSlots = Set(rooms.filter { $0.page == page }.map(\.slot))
            let available = (0..<9).filter { slot in
                guard !roomSlots.contains(slot) else { return false }
                let point = Self.center(of: slot)
                return !reserved.contains {
                    abs($0.center.x - point.x) < ($0.size.width + CanvasWidget.tileSide) / 2 &&
                    abs($0.center.y - point.y) < ($0.size.height + CanvasWidget.tileSide) / 2
                }
            }
            if let slot = available.min(by: { distance(Self.center(of: $0), position) < distance(Self.center(of: $1), position) }) {
                return insert(template, page: page, slot: slot)
            }
        }
        return insert(template, page: pageCount, slot: 0)
    }

    static func center(of slot: Int) -> CGPoint {
        CGPoint(x: 95 + 177 * (slot % 3), y: 95 + 177 * (slot / 3))
    }

    private func insert(_ template: RoomTemplate, page: Int, slot: Int) -> RoomTile {
        let room = RoomTile(id: UUID(), template: template, page: page, slot: slot, name: template.rawValue)
        layout.rooms.append(room)
        save()
        return room
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }
}

struct RoomSetup: View {
    let room: RoomTile
    let onBack: () -> Void

    @State private var photo: NSImage?
    @State private var preview: RoomLightingPreview?
    @State private var lights: [Bool] = []
    @State private var showsImporter = false
    @State private var isPreparing = false
    @State private var error: String?

    var body: some View {
        ZStack {
            if isPreparing {
                setupPanel {
                    VStack(spacing: 16) {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .controlSize(.large)
                        Text("Processing room photo…")
                            .font(.system(.callout, weight: .medium))
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if let photo {
                roomPhoto(photo)
            } else {
                setupPanel {
                    VStack(spacing: 12) {
                        addPhotoButton
                        if let error {
                            Text(error).font(.callout).multilineTextAlignment(.center)
                        }
                    }
                    .padding(30)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            RoomBackButton(label: "Back to dashboard", action: onBack).padding(34)
        }
        .overlay(alignment: .bottom) {
            if let error, photo != nil, !isPreparing {
                VStack(spacing: 10) {
                    Text(error).font(.callout).multilineTextAlignment(.center)
                    Button("Retry processing") { Task { await processPhoto() } }
                    Button("Choose another photo") { showsImporter = true }
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .padding(26)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if preview != nil, !isPreparing {
                Button {
                    updateLights(Array(repeating: !lights.contains(true), count: lights.count))
                } label: {
                    Image(systemName: lights.contains(true) ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 21))
                        .frame(width: 58, height: 58)
                        .modifier(RoomGlass())
                        .contentShape(.interaction, Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lights.contains(true) ? "Turn all lights off" : "Turn all lights on")
                .padding(34)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(room.displayName)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .task(id: room.id) {
            if FileManager.default.fileExists(atPath: Self.photoURL(for: room.id).path) {
                await processPhoto()
            }
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): importPhoto(url)
            case .failure: error = "Couldn’t open the selected photo."
            }
        }
    }

    private func setupPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let inset = CanvasWidget.edgeInset
        let shape = RoundedRectangle(cornerRadius: CanvasWidget.cornerRadius(inset, inset), style: .continuous)
        return content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(DashboardGlass(shape: shape))
            .clipShape(shape)
            .padding(inset)
    }

    private var addPhotoButton: some View {
        Button { showsImporter = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 25, weight: .medium))
                .frame(width: 70, height: 70)
                .modifier(RoomGlass())
                .contentShape(.interaction, Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add room photo")
        .help("Add room photo")
    }

    private func roomPhoto(_ image: NSImage) -> some View {
        GeometryReader { geometry in
            let scale = max(geometry.size.width / image.size.width, geometry.size.height / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            if size.width > geometry.size.width + 1 {
                ScrollView(.horizontal) { photoContent(image, size: size) }
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(.center)
            } else if size.height > geometry.size.height + 1 {
                ScrollView(.vertical) { photoContent(image, size: size) }
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(.top)
            } else {
                photoContent(image, size: size)
            }
        }
        .clipped()
        .accessibilityLabel("Photo of (room.displayName)")
    }

    private func photoContent(_ image: NSImage, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: image).resizable().frame(width: size.width, height: size.height)
            if let preview {
                ForEach(preview.fixtures.indices, id: \.self) { index in
                    let fixture = preview.fixtures[index]
                    Button {
                        var next = lights
                        next[index].toggle()
                        updateLights(next)
                    } label: {
                        Circle()
                            .fill(lights[index] ? Color(red: 1, green: 0.82, blue: 0.49) : .clear)
                            .padding(4)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 1.8) }
                            .frame(width: 17, height: 17)
                            .frame(width: max(44, size.width * fixture.width),
                                   height: max(44, size.height * fixture.height))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fixture.name)
                    .accessibilityValue(lights[index] ? "On" : "Off")
                    .position(x: size.width * fixture.x, y: size.height * fixture.y)
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func updateLights(_ next: [Bool]) {
        guard let image = preview?.image(lights: next) else { return }
        lights = next
        photo = image
    }

    private func processPhoto() async {
        isPreparing = true
        error = nil
        let destination = Self.photoURL(for: room.id)
        defer { isPreparing = false }
        do {
            let directory = try await RoomPhotoPipeline.shared.prepare(destination)
            let prepared = try RoomLightingPreview(directory: directory)
            let initialLights = Array(repeating: prepared.sourceOn, count: prepared.fixtures.count)
            guard let image = prepared.image(lights: initialLights) else {
                throw RoomPhotoPipeline.ProcessingError("Couldn’t display the processed photo.")
            }
            lights = initialLights
            photo = image
            preview = prepared
        } catch {
            preview = nil
            photo = NSImage(contentsOf: destination)
            self.error = error.localizedDescription
        }
    }

    private func importPhoto(_ sourceURL: URL) {
        isPreparing = true
        error = nil
        let destination = Self.photoURL(for: room.id)
        Task {
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.preparePhoto(from: sourceURL, to: destination)
            }.value
            if prepared {
                await processPhoto()
            } else {
                isPreparing = false
                error = "Couldn’t prepare this photo. Try another image."
            }
        }
    }

    private static func photoURL(for id: UUID) -> URL {
        URL.applicationSupportDirectory
            .appending(path: "HomeViewPreview/RoomPhotos", directoryHint: .isDirectory)
            .appending(path: id.uuidString + ".jpg")
    }

    nonisolated private static func preparePhoto(from url: URL, to destination: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096
              ] as CFDictionary) else { return false }
        let data = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { return false }
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (data as Data).write(to: destination, options: .atomic)
            let manifest = RoomPhotoPipeline.outputDirectory(for: destination)
                .appending(path: "manifest.json")
            if FileManager.default.fileExists(atPath: manifest.path) {
                try FileManager.default.removeItem(at: manifest)
            }
            return true
        } catch {
            return false
        }
    }
}
