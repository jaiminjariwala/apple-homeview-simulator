import SwiftUI
import UniformTypeIdentifiers
import CoreImage

struct PhotoCanvas: View {
    enum Mode { case marking, mapping }
    @ObservedObject var draft: RoomDraft
    let mode: Mode
    var displayedImage: UIImage?
    var showsAllLightsControl = false
    @State private var stroke: [CGPoint] = []
    @State private var didMovePin = false
    @State private var dropTarget = false
    @State private var movingPin: (id: UUID, origin: CGPoint)?

    static func imageRect(image: CGSize, container: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return .zero }
        let scale = min(container.width / image.width, container.height / image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2, width: size.width, height: size.height)
    }

    var body: some View {
        GeometryReader { proxy in
            let photo = displayedImage ?? draft.image ?? .demoRoom
            let rect = Self.imageRect(image: photo.size, container: proxy.size)
            ZStack(alignment: .topLeading) {
                Color.black
                Image(uiImage: photo).resizable().scaledToFit().frame(width: proxy.size.width, height: proxy.size.height)
                    .accessibilityHidden(true)
                if stroke.count > 1 {
                    Path { path in
                        path.addLines(stroke)
                    }.stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .allowsHitTesting(false)
                }
                ForEach(Array(draft.fixtures.enumerated()), id: \.element.id) { index, mark in
                    let center = CGPoint(x: rect.minX + mark.x * rect.width, y: rect.minY + mark.y * rect.height)
                    if let outline = mark.outline, !outline.isEmpty {
                        Path { path in
                            path.addLines(outline.map { point in
                                CGPoint(x: center.x + (point.x - 0.5) * mark.width * rect.width,
                                        y: center.y + (point.y - 0.5) * mark.height * rect.height)
                            })
                            path.closeSubpath()
                        }.fill(Color.companionAccent.opacity(0.12))
                            .overlay {
                                Path { path in
                                    path.addLines(outline.map { point in
                                        CGPoint(x: center.x + (point.x - 0.5) * mark.width * rect.width,
                                                y: center.y + (point.y - 0.5) * mark.height * rect.height)
                                    })
                                    path.closeSubpath()
                                }.stroke(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            }.allowsHitTesting(false)
                    } else if mark.width > 0.10 || mark.height > 0.10 {
                        Ellipse().stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .frame(width: mark.width * rect.width, height: mark.height * rect.height)
                            .position(center).allowsHitTesting(false)
                    }
                    Button {
                        if mode == .mapping { draft.tapFixture(mark.id) }
                        else { draft.message = "Rename \(mark.name) below, or drag its marker to adjust." }
                    } label: {
                        Circle().fill(.black.opacity(0.18))
                            .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                            .overlay {
                                if mode != .mapping || mark.isOn {
                                    Circle().fill(Color(red: 1, green: 0.87, blue: 0.57))
                                        .frame(width: 5, height: 5)
                                }
                            }
                            .frame(width: 15, height: 15)
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: max(rect.minX + 17, min(rect.maxX - 17, center.x)), y: max(rect.minY + 17, min(rect.maxY - 17, center.y)))
                    .accessibilityLabel(mark.name)
                    .accessibilityValue(mark.accessoryID == nil ? "Not linked" : "Linked, \(mark.isOn ? "on" : "off")")
                    .accessibilityIdentifier("fixture-pin-\(index)")
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard mode == .marking, rect.contains(value.startLocation) else { return }
                if stroke.isEmpty && movingPin == nil {
                    let nearest = draft.fixtures.min {
                        hypot($0.x * rect.width + rect.minX - value.startLocation.x, $0.y * rect.height + rect.minY - value.startLocation.y) <
                        hypot($1.x * rect.width + rect.minX - value.startLocation.x, $1.y * rect.height + rect.minY - value.startLocation.y)
                    }
                    if let mark = nearest {
                        let center = CGPoint(x: rect.minX + mark.x * rect.width, y: rect.minY + mark.y * rect.height)
                        if hypot(center.x - value.startLocation.x, center.y - value.startLocation.y) < 24 {
                            movingPin = (mark.id, center)
                        }
                    }
                    if movingPin == nil { stroke = [value.startLocation] }
                }
                if let pin = movingPin, let index = draft.fixtures.firstIndex(where: { $0.id == pin.id }) {
                    guard hypot(value.translation.width, value.translation.height) >= 8 else { return }
                    if !didMovePin { draft.beginMovingMark(); didMovePin = true }
                    draft.fixtures[index].x = min(1, max(0, (pin.origin.x + value.translation.width - rect.minX) / rect.width))
                    draft.fixtures[index].y = min(1, max(0, (pin.origin.y + value.translation.height - rect.minY) / rect.height))
                } else {
                    let point = CGPoint(x: min(rect.maxX, max(rect.minX, value.location.x)), y: min(rect.maxY, max(rect.minY, value.location.y)))
                    if let last = stroke.last, hypot(last.x - point.x, last.y - point.y) >= 2 { stroke.append(point) }
                }
            }.onEnded { value in
                defer { stroke = []; movingPin = nil; didMovePin = false }
                guard mode == .marking, rect.contains(value.startLocation), movingPin == nil else { return }
                let points = stroke.isEmpty ? [value.startLocation] : stroke
                let minX = points.map(\.x).min()!, maxX = points.map(\.x).max()!
                let minY = points.map(\.y).min()!, maxY = points.map(\.y).max()!
                guard max(maxX - minX, maxY - minY) >= 8 else {
                    draft.addMark(x: (value.startLocation.x - rect.minX) / rect.width, y: (value.startLocation.y - rect.minY) / rect.height)
                    return
                }
                let width = max(rect.width * 0.035, maxX - minX), height = max(rect.height * 0.035, maxY - minY)
                let center = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
                let outline = points.map { FixturePoint(x: ($0.x - center.x) / width + 0.5, y: ($0.y - center.y) / height + 0.5) }
                draft.addMark(x: (center.x - rect.minX) / rect.width, y: (center.y - rect.minY) / rect.height,
                              width: width / rect.width, height: height / rect.height, outline: outline)
            }, including: mode == .marking ? .all : .subviews)
            .onDrop(of: [UTType.plainText.identifier], isTargeted: $dropTarget) { providers, location in
                guard mode == .mapping, rect.contains(location), let provider = providers.first,
                      provider.canLoadObject(ofClass: NSString.self) else { return false }
                let closest = draft.fixtures.min {
                    hypot($0.x * rect.width + rect.minX - location.x, $0.y * rect.height + rect.minY - location.y) < hypot($1.x * rect.width + rect.minX - location.x, $1.y * rect.height + rect.minY - location.y)
                }
                guard let closest else { return false }
                let distance = hypot(closest.x * rect.width + rect.minX - location.x, closest.y * rect.height + rect.minY - location.y)
                guard distance < max(48, max(closest.width * rect.width, closest.height * rect.height) / 2) else {
                    draft.message = "Drop the light directly onto a fixture marker."; return false
                }
                let fixtureID = closest.id
                provider.loadObject(ofClass: NSString.self) { value, _ in
                    guard let text = value as? String, let accessoryID = UUID(uuidString: text) else { return }
                    Task { @MainActor in draft.map(accessoryID, to: fixtureID) }
                }
                return true
            }
            .overlay { if dropTarget { RoundedRectangle(cornerRadius: 22).stroke(Color.companionAccent, lineWidth: 3).allowsHitTesting(false) } }
        }
        .overlay(alignment: .bottomTrailing) {
            if showsAllLightsControl {
                let anyOn = draft.fixtures.contains(where: \.isOn)
                Button { draft.setAll(!anyOn) } label: {
                    Image(systemName: anyOn ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(anyOn ? Color.yellow : Color.white).frame(width: 44, height: 44)
                        .companionGlass(cornerRadius: 22, clear: true)
                }.buttonStyle(.plain).padding(14)
                    .accessibilityLabel(anyOn ? "Turn all lights off" : "Turn all lights on")
                    .accessibilityValue("\(draft.fixtures.filter(\.isOn).count) of \(draft.fixtures.count) on")
                    .accessibilityIdentifier("room-toggle-lights")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("room-photo-canvas")
    }
}

final class DemoLightingRenderer {
    static let shared = DemoLightingRenderer()
    private let renderedImages: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>(); cache.totalCostLimit = 48 * 1024 * 1024; return cache
    }()
    private let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!])
    private let on: CIImage
    private let off: CIImage
    private let onPhoto: UIImage
    private let offPhoto: UIImage
    private let masks: [CIImage]

    private init() {
        onPhoto = .demoRoom
        offPhoto = UIImage(contentsOfFile: Bundle.main.url(forResource: "DemoRoomOff", withExtension: "webp")!.path)!
        on = CIImage(cgImage: onPhoto.cgImage!)
        let ambient = CIImage(cgImage: offPhoto.cgImage!)
        off = ambient.transformed(by: CGAffineTransform(scaleX: on.extent.width / ambient.extent.width, y: on.extent.height / ambient.extent.height))
        let centers: [(Double, Double, Double, Double)] = [(0.45,0.10,0.27,0.34),(0.033,0.43,0.16,0.22),(0.23,0.33,0.17,0.25),(0.75,0.34,0.20,0.26)]
        let width = 160, height = 200
        var channels = Array(repeating: [Float](repeating: 0, count: width * height), count: 4)
        for y in 0..<height {
            for x in 0..<width {
                let px = Double(x) / Double(width), py = 1 - Double(y) / Double(height)
                let weights = centers.map { c in exp(-0.5 * (pow((px-c.0)/c.2,2) + pow((py-c.1)/c.3,2))) }
                let total = max(0.15, weights.reduce(0,+))
                for i in 0..<4 { channels[i][y*width+x] = Float(weights[i]/total) }
            }
        }
        let extent = on.extent
        masks = channels.map { pixels in
            CIImage(bitmapData: pixels.withUnsafeBufferPointer { Data(buffer: $0) }, bytesPerRow: width * 4,
                    size: CGSize(width: width, height: height), format: .Rf, colorSpace: nil)
                .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x:1,y:0,z:0,w:0), "inputGVector": CIVector(x:1,y:0,z:0,w:0), "inputBVector": CIVector(x:1,y:0,z:0,w:0)])
                .transformed(by: CGAffineTransform(scaleX: extent.width / Double(width), y: extent.height / Double(height)))
        }
    }
    private let bedroomOnePhotos: [UIImage] = ["00", "01", "10", "11"].map {
        UIImage(contentsOfFile: Bundle.main.url(forResource: "BedroomOne" + $0, withExtension: "png")!.path)!
    }

    func image(for fixtures: [FixtureMark], scene: String? = nil) -> UIImage {
        let channels = fixtures.filter(\.isOn).compactMap(\.demoChannel).sorted().map(String.init).joined(separator: ",")
        let key = ((scene ?? "bedroom-two") + ":" + channels) as NSString
        if let cached = renderedImages.object(forKey: key) { return cached }
        let image = renderImage(for: fixtures, scene: scene)
        renderedImages.setObject(image, forKey: key, cost: (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0))
        return image
    }

    private func renderImage(for fixtures: [FixtureMark], scene: String?) -> UIImage {
        if scene == "bathroom-one" { return BathroomLightingRenderer.shared.image(for: fixtures) }
        if scene == "bedroom-one" {
            let ceiling = fixtures.contains { $0.demoChannel == 0 && $0.isOn }
            let lamp = fixtures.contains { $0.demoChannel == 1 && $0.isOn }
            return bedroomOnePhotos[(ceiling ? 2 : 0) + (lamp ? 1 : 0)]
        }
        let enabled = Set(fixtures.filter(\.isOn).compactMap(\.demoChannel))
        if enabled.count == 4 { return onPhoto }
        guard let first = enabled.first else { return offPhoto }
        let mask = enabled.subtracting([first]).reduce(masks[first]) { result, index in
            masks[index].applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: result])
        }
        let result = on.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: off, kCIInputMaskImageKey: mask])
        guard let cg = context.createCGImage(result, from: on.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return onPhoto }
        return UIImage(cgImage: cg)
    }
}

// Uses the same three compact relighting masks as Mac HomeView, including the
// left vanity sconce's reflection. The original source photos stay unchanged.
private final class BathroomLightingRenderer {
    static let shared = BathroomLightingRenderer()
    private let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!])
    private let on: CIImage
    private let off: CIImage
    private let offPhoto: UIImage
    private let masks: [CIImage]
    private init() {
        let full = UIImage(contentsOfFile: Bundle.main.url(forResource: "BathroomOneOn", withExtension: "webp")!.path)!
        let ambient = UIImage(contentsOfFile: Bundle.main.url(forResource: "BathroomOneOff", withExtension: "webp")!.path)!
        offPhoto = ambient
        let source = CIImage(cgImage: full.cgImage!)
        on = source
        let background = CIImage(cgImage: ambient.cgImage!)
        off = background.transformed(by: CGAffineTransform(scaleX: source.extent.width / background.extent.width, y: source.extent.height / background.extent.height))
        let areas: [[(Double, Double, Double, Double, Double)]] = [
            [(0.352, 0.089, 0.105, 0.096, 1.50)],
            [(0.682, 0.336, 0.055, 0.112, 1.45), (0.759, 0.337, 0.022, 0.042, 1.10)],
            [(0.947, 0.243, 0.092, 0.144, 1.48)]
        ]
        let width = 240, height = Int((source.extent.height * 240 / source.extent.width).rounded())
        func lobe(_ distance: Double, _ radius: Double) -> Double {
            let t = distance / radius, weight = max(0, 1 - t * t)
            return weight * weight
        }
        masks = areas.map { fixtures in
            var weights = [Float](repeating: 0, count: width * height)
            for row in 0..<height {
                let y = (Double(row) + 0.5) / Double(height)
                for column in 0..<width {
                    let x = (Double(column) + 0.5) / Double(width)
                    let weight = fixtures.reduce(0.0) { $0 + $1.4 * lobe(x - $1.0, 2 * $1.2) * lobe(y - $1.1, 1.7 * $1.3) }
                    weights[row * width + column] = Float(min(1, weight))
                }
            }
            return CIImage(bitmapData: weights.withUnsafeBufferPointer { Data(buffer: $0) }, bytesPerRow: width * MemoryLayout<Float>.size,
                           size: CGSize(width: width, height: height), format: .Rf, colorSpace: nil)
                .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1,y: 0,z: 0,w: 0), "inputGVector": CIVector(x: 1,y: 0,z: 0,w: 0), "inputBVector": CIVector(x: 1,y: 0,z: 0,w: 0)])
                .clampedToExtent()
                .transformed(by: CGAffineTransform(scaleX: source.extent.width / CGFloat(width), y: source.extent.height / CGFloat(height)))
                .cropped(to: source.extent)
        }
    }
    func image(for fixtures: [FixtureMark]) -> UIImage {
        let enabled = Set(fixtures.filter(\.isOn).compactMap(\.demoChannel)).filter { masks.indices.contains($0) }
        guard let first = enabled.first else { return offPhoto }
        let mask = enabled.dropFirst().reduce(masks[first]) { masks[$1].applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: $0]) }
        let result = on.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: off, kCIInputMaskImageKey: mask])
        guard let cg = context.createCGImage(result, from: on.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return offPhoto }
        return UIImage(cgImage: cg)
    }
}
