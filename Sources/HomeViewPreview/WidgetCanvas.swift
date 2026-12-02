import SwiftUI

enum CanvasWidget: String, CaseIterable, Identifiable {
    case thermostat = "Thermostat", clock = "Analog Clock", night = "Good Night"
    case intercom = "Intercom", door = "Door Lock", bedroom = "Bedroom Lights"
    case bedroomTwo = "Bedroom 2", bathroomOne = "Bathroom 1"

    var page: Int {
        switch self {
        case .bedroomTwo, .bathroomOne: 1
        default: 0
        }
    }

    var isRoom: Bool {
        switch self {
        case .bedroom, .bedroomTwo, .bathroomOne: true
        default: false
        }
    }

    static let tileSide: CGFloat = 167
    static let edgeInset = RoomDashboardLayout.center(of: 0).x - tileSide / 2

    static func cornerRadius(_ horizontalInset: CGFloat, _ verticalInset: CGFloat) -> CGFloat {
        // Keep the glass rim concentric with the display aperture.
        max(32, 77 - max(horizontalInset, verticalInset))
    }

    var id: Self { self }
    var size: CGSize {
        switch self {
        case .thermostat: CGSize(width: 344, height: 344)
        default: CGSize(width: Self.tileSide, height: Self.tileSide)
        }
    }
    var center: CGPoint {
        switch self {
        case .thermostat: CGPoint(x: 184, y: 184)
        case .clock: CGPoint(x: 449, y: 95)
        case .night: CGPoint(x: 449, y: 272)
        case .intercom: CGPoint(x: 95, y: 449)
        case .door: CGPoint(x: 272, y: 449)
        case .bedroom: CGPoint(x: 449, y: 449)
        case .bedroomTwo: CGPoint(x: 95, y: 95)
        case .bathroomOne: CGPoint(x: 272, y: 95)
        }
    }
}

struct DashboardWallpaper: View {
    private static let image = Bundle.module.url(forResource: "FamilyWallpaper", withExtension: "png", subdirectory: "Resources")
        .flatMap(NSImage.init(contentsOf:))

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image).resizable().scaledToFill().frame(width: 544, height: 544)
                .clipped().accessibilityHidden(true)
        }
    }
}

struct WidgetCanvas: View {
    @State private var temperature = 68
    @State private var doorLocked = true
    @State private var intercomActive = false

    @State private var isEditing = false
    @State private var showsTray = false
    @State private var trayScrollOffset: CGFloat = 0
    @FocusState private var renamingRoom: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject var layout: RoomDashboardLayout
    @ObservedObject var room: RoomLights
    @ObservedObject var bedroomTwo: RoomLights
    @ObservedObject var bathroomOne: RoomLights
    @Binding var page: Int?
    let openRoom: () -> Void
    let openBedroomTwo: () -> Void
    let openBathroomOne: () -> Void
    let openSetup: (RoomTile) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            DashboardWallpaper()
            Color.black.opacity(0.12).allowsHitTesting(false)
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(0..<layout.pageCount, id: \.self) { index in
                        dashboardPage(index).id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .simultaneousGesture(
                DragGesture(minimumDistance: 28).onEnded { gesture in
                    let delta = gesture.translation
                    guard abs(delta.width) > 1.5 * abs(delta.height) else { return }
                    let target = (page ?? 0) + (delta.width < 0 ? 1 : -1)
                    goToPage(min(layout.pageCount - 1, max(0, target)))
                }
            )
            if !showsTray {
                HStack(spacing: 2) {
                    ForEach(0..<layout.pageCount, id: \.self) { pageButton($0) }
                }
                .position(x: 272, y: 537)
            }
            gallery
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(showsTray)
                .accessibilityHidden(!showsTray)
                .zIndex(1)

            if isEditing {
                editorControl("plus", "Add room tile") {
                    renamingRoom = nil
                    withAnimation(editorAnimation) { showsTray.toggle() }
                }
                .position(x: 54, y: 47)
                .zIndex(2)

                editorControl("checkmark", "Done editing") { finishEditing() }
                    .keyboardShortcut(.cancelAction)
                    .position(x: 490, y: 47)
                    .zIndex(2)
            }
        }
        .frame(width: 544, height: 544)
        .foregroundStyle(.white)
        .onChange(of: layout.pageCount) { _, count in
            if let page, page >= count { goToPage(count - 1) }
        }
    }

    private var editorAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }

    private func dashboardPage(_ index: Int) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 1) { isEditing = true }

            ForEach(CanvasWidget.allCases.filter { $0.page == index && layout.isVisible($0) }) { kind in
                builtInTile(kind).position(kind.center)
            }
            ForEach(layout.rooms.filter { $0.page == index }) { room in
                customTile(room).position(room.center)
            }
        }
        .frame(width: 544, height: 544)
        .dropDestination(for: String.self) { items, point in
            guard isEditing, showsTray, let value = items.first,
                  let template = RoomTemplate(rawValue: value) else { return false }
            let room = layout.add(template, on: index, near: point)
            withAnimation(editorAnimation) { showsTray = false }
            goToPage(room.page)
            return true
        }
    }

    @ViewBuilder private func builtInTile(_ kind: CanvasWidget) -> some View {
        let tile = widget(kind).frame(width: kind.size.width, height: kind.size.height)
        if isEditing {
            editableTile(name: kind.rawValue, size: kind.size, center: kind.center, remove: { layout.remove(kind) }) {
                tile.allowsHitTesting(false).accessibilityHidden(true)
            }
        } else if kind.isRoom {
            tile
        } else {
            tile.simultaneousGesture(LongPressGesture(minimumDuration: 1).onEnded { _ in isEditing = true })
        }
    }

    @ViewBuilder private func customTile(_ room: RoomTile) -> some View {
        let side = CanvasWidget.tileSide
        let size = CGSize(width: side, height: side)
        let shape = tileShape(at: room.center, size: size)
        if isEditing {
            editableTile(name: room.displayName, size: size, center: room.center, remove: { layout.remove(room) }) {
                VStack(spacing: 0) {
                    Image(systemName: room.symbol).font(.system(size: 44, weight: .medium))
                        .frame(maxHeight: .infinity)
                    TextField("Room name", text: Binding(
                        get: { room.name },
                        set: { layout.rename(room, to: $0) }
                    ))
                    .font(.system(size: 17, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .tint(.white)
                    .focused($renamingRoom, equals: room.id)
                    .onSubmit { renamingRoom = nil }
                    .accessibilityLabel("Room name")
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    Color.clear.modifier(DashboardGlass(shape: shape)).allowsHitTesting(false)
                }
                .environment(\.colorScheme, .dark)
            }
        } else {
            face(shape, room.symbol, room.displayName, "")
                .frame(width: size.width, height: size.height)
                .onLongPressGesture(minimumDuration: 1) { openSetup(room) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(room.displayName)
                .accessibilityAction(named: Text("Open room")) { openSetup(room) }
        }
    }

    private func editableTile<Content: View>(name: String, size: CGSize, center: CGPoint,
                                             remove: @escaping () -> Void,
                                             @ViewBuilder content: () -> Content) -> some View {
        let motion: CGFloat = reduceMotion ? 0 : 1
        return ZStack(alignment: .topLeading) {
            content()
            Button(action: remove) {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 25, height: 25)
                    .background(.regularMaterial, in: Circle())
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name)")
            .padding(.leading, 10)
            .padding(.top, center.y - size.height / 2 < 18 && center.x - size.width / 2 < 18 ? 52 : 8)
        }
        .frame(width: size.width, height: size.height)
        .keyframeAnimator(initialValue: CGPoint(x: -1, y: 0), repeating: true) { view, point in
            view.offset(x: point.x * motion, y: point.y * motion)
        } keyframes: { _ in
            KeyframeTrack(\.x) {
                CubicKeyframe(0, duration: 0.075)
                CubicKeyframe(1, duration: 0.075)
                CubicKeyframe(0, duration: 0.075)
                CubicKeyframe(-1, duration: 0.075)
            }
            KeyframeTrack(\.y) {
                CubicKeyframe(-1.35, duration: 0.075)
                CubicKeyframe(0, duration: 0.075)
                CubicKeyframe(-1.35, duration: 0.075)
                CubicKeyframe(0, duration: 0.075)
            }
        }
    }

    private var gallery: some View {
        let side = CanvasWidget.tileSide - 2
        let gap: CGFloat = 12
        let contentWidth = side * 3 + gap * 2
        let horizontalPadding = (544 - contentWidth) / 2
        let bottomPadding = CanvasWidget.edgeInset
        // The display aperture clips the tray at the lower corners.
        let trayShape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24,
                                               style: .continuous)
        let outerCardRadius = CanvasWidget.cornerRadius(horizontalPadding, bottomPadding)
        let trayColor = Color(red: 37.0 / 255, green: 36.0 / 255, blue: 35.0 / 255)
        return ScrollView(.horizontal) {
            HStack(spacing: gap) {
                ForEach(Array(RoomTemplate.galleryCases.enumerated()), id: \.element) { index, template in
                    let leadingGap = CGFloat(index) * (side + gap) - trayScrollOffset
                    let trailingGap = contentWidth - leadingGap - side
                    let cardShape = UnevenRoundedRectangle(
                        topLeadingRadius: 23,
                        bottomLeadingRadius: max(23, outerCardRadius - max(0, leadingGap)),
                        bottomTrailingRadius: max(23, outerCardRadius - max(0, trailingGap)),
                        topTrailingRadius: 23,
                        style: .continuous
                    )
                    face(cardShape, template.symbol, template.rawValue, "")
                        .frame(width: side, height: side)
                        .draggable(template.rawValue)
                        .accessibilityLabel(template.rawValue)
                        .accessibilityAction(named: Text("Add \(template.rawValue)")) {
                            let room = layout.add(template, on: page ?? 0, near: CGPoint(x: 272, y: 272))
                            withAnimation(editorAnimation) { showsTray = false }
                            goToPage(room.page)
                        }
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.x + geometry.contentInsets.leading
        } action: { _, offset in
            trayScrollOffset = offset
        }
        .onAppear { trayScrollOffset = 0 }
        .frame(width: contentWidth, height: side)
        .clipped()
        .padding(.horizontal, horizontalPadding)
        .padding(.top, horizontalPadding)
        .padding(.bottom, bottomPadding)
        .background(trayColor, in: trayShape)
        .clipShape(trayShape)
        .frame(width: 544)
        .offset(y: showsTray ? 0 : side + horizontalPadding + bottomPadding)
    }

    private func editorControl(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 42, height: 42)
                .modifier(RoomGlass())
                .contentShape(.interaction, Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .help(name)
    }

    private func finishEditing() {
        renamingRoom = nil
        withAnimation(editorAnimation) {
            showsTray = false
            isEditing = false
        }
    }

    private func roomLightTile(_ shape: UnevenRoundedRectangle, icon: String, title: String, detail: String,
                               roomName: String, lights: RoomLights, open: @escaping () -> Void) -> some View {
        let on = lights.count > 0
        return Button { lights.toggleAll() } label: {
            face(shape, on ? icon + ".fill" : icon, title, detail)
        }
        .buttonStyle(.plain)
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 1, maximumDistance: 12)
                .exclusively(before: TapGesture())
                .onEnded { result in
                    switch result {
                    case .first: open()
                    case .second: lights.toggleAll()
                    }
                }
        )
        .accessibilityLabel("\(roomName) lights")
        .accessibilityValue("\(lights.count) of \(lights.lights.count) on")
        .accessibilityAction(named: Text("Open \(roomName)")) { open() }
    }

    private func goToPage(_ index: Int) {
        withAnimation(.easeInOut(duration: 0.23)) { page = index }
    }

    private func pageButton(_ index: Int) -> some View {
        Button { goToPage(index) } label: {
            Circle()
                .fill(.white.opacity((page ?? 0) == index ? 1 : 0.45))
                .frame(width: 5, height: 5)
                .shadow(color: .black.opacity(0.45), radius: 1)
                .frame(width: 16, height: 14)
                .contentShape(.interaction, Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dashboard page \(index + 1) of \(layout.pageCount)")
        .accessibilityAddTraits((page ?? 0) == index ? .isSelected : [])
    }

    private func tileShape(at center: CGPoint, size: CGSize) -> UnevenRoundedRectangle {
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        let radius = CanvasWidget.cornerRadius
        let left = center.x - half.width, right = 544 - center.x - half.width
        let top = center.y - half.height, bottom = 544 - center.y - half.height
        return UnevenRoundedRectangle(topLeadingRadius: radius(left, top),
                                           bottomLeadingRadius: radius(left, bottom),
                                           bottomTrailingRadius: radius(right, bottom),
                                           topTrailingRadius: radius(right, top), style: .continuous)
    }

    @ViewBuilder private func widget(_ kind: CanvasWidget) -> some View {
        let shape = tileShape(at: kind.center, size: kind.size)
        switch kind {
        case .clock:
            AnalogDial().modifier(DashboardGlass(shape: Circle()))
        case .thermostat:
            ZStack(alignment: .bottom) {
                Text("\(temperature)").font(.system(size: 145, weight: .medium))
                    .monospacedDigit().frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: -19)
                HStack {
                    playerButton("chevron.down", "Lower temperature") { temperature = max(50, temperature - 1) }
                    Spacer()
                    tileLabel("Thermostat", "Living Room")
                    Spacer()
                    playerButton("chevron.up", "Raise temperature") { temperature = min(90, temperature + 1) }
                }.font(.title.bold()).padding(24)
            }.modifier(DashboardGlass(shape: shape))
        case .bedroom:
            roomLightTile(shape, icon: "lamp.ceiling", title: "Lights", detail: "Bedroom",
                          roomName: "Bedroom", lights: room, open: openRoom)
        case .bedroomTwo:
            roomLightTile(shape, icon: "lamp.ceiling", title: kind.rawValue, detail: "Lights",
                          roomName: kind.rawValue, lights: bedroomTwo, open: openBedroomTwo)
        case .bathroomOne:
            roomLightTile(shape, icon: "lightbulb.2", title: kind.rawValue, detail: "Lights",
                          roomName: kind.rawValue, lights: bathroomOne, open: openBathroomOne)
        case .night:
            Button {
                room.lights = Array(repeating: false, count: room.lights.count)
                doorLocked = true
            } label: { face(shape, "moon.stars.fill", "Good Night", "Scene") }.buttonStyle(.plain)
        case .door:
            Button { doorLocked.toggle() } label: {
                face(shape, doorLocked ? "lock.fill" : "lock.open.fill", "Door Lock", "Front Door")
            }.buttonStyle(.plain).accessibilityValue(doorLocked ? "Locked" : "Unlocked")
        case .intercom:
            Button { intercomActive.toggle() } label: {
                face(shape, "waveform", "Intercom", intercomActive ? "Active" : "Everywhere")
            }.buttonStyle(.plain)

        }
    }

    private func tileLabel(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 17, weight: .semibold))
            if !detail.isEmpty {
                Text(detail).font(.system(size: 16)).foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private func face(_ shape: UnevenRoundedRectangle, _ symbol: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 0) {
            Image(systemName: symbol).font(.system(size: 44, weight: .medium))
                .frame(maxHeight: .infinity)
            tileLabel(title, detail).padding(.bottom, 24)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(DashboardGlass(shape: shape))
            .contentShape(.interaction, Rectangle())
    }

    private func playerButton(_ icon: String,_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 30,height: 28) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
}

struct DashboardGlass<S: Shape>: ViewModifier {
    let shape: S

    @ViewBuilder func body(content: Content) -> some View {
        let face = content.foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 1)
        if #available(macOS 26, *) {
            face.glassEffect(.clear.tint(.black.opacity(0.23)), in: shape)
        } else {
            face.background(.ultraThinMaterial, in: shape).environment(\.colorScheme, .dark)
        }
    }
}

private struct AnalogDial: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(center.x, center.y)
                func stroke(_ turn: Double, from start: Double, to end: Double, width: CGFloat) {
                    let angle = turn * 2 * Double.pi
                    func point(_ distance: Double) -> CGPoint {
                        CGPoint(x: center.x + sin(angle) * radius * distance,
                                y: center.y - cos(angle) * radius * distance)
                    }
                    var line = Path()
                    line.move(to: point(start))
                    line.addLine(to: point(end))
                    context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
                for tick in 0..<12 { stroke(Double(tick)/12, from: 0.72, to: 0.90, width: 4.6) }
                let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: timeline.date)
                let seconds = Double(parts.second ?? 0) / 60
                let minutes = (Double(parts.minute ?? 0) + seconds) / 60
                let hours = (Double(parts.hour ?? 0) + minutes) / 12
                for (turn, length) in [(hours, 0.51), (minutes, 0.86)] {
                    stroke(turn, from: 0.03, to: 0.18, width: 2)
                    stroke(turn, from: 0.17, to: length, width: 6)
                }
                stroke(seconds, from: -0.15, to: 0.94, width: 1)
                let hub = Path(ellipseIn: CGRect(x: center.x-3, y: center.y-3, width: 6, height: 6))
                context.fill(hub, with: .color(.gray))
                context.stroke(hub, with: .color(.white), lineWidth: 1.6)
            }.accessibilityLabel(timeline.date.formatted(date: .omitted, time: .shortened))
        }
    }
}
