import SwiftUI

@main
struct HomeViewCompanionApp: App {
    @StateObject private var store = RoomStore()
    @StateObject private var wallpaper = HomeWallpaperStore()
    var body: some Scene {
        WindowGroup {
            DashboardView().environmentObject(store).environmentObject(wallpaper).tint(.orange)
        }
    }
}

struct HomeWallpaper: View {
    @EnvironmentObject private var wallpaper: HomeWallpaperStore
    var body: some View {
        WallpaperSurface(preset: wallpaper.preset, photo: wallpaper.photo, blurred: wallpaper.blurred)
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DashboardView: View {
    @EnvironmentObject private var store: RoomStore
    @EnvironmentObject private var wallpaper: HomeWallpaperStore
    private struct CaptureRoute: Identifiable { let id = UUID(); let demo: Bool }
    @State private var captureRoute: CaptureRoute?
    @State private var selectedRoom: SavedRoom?
    @State private var showDemoRoom = false
    @State private var showsSettings = false
    @State private var lightsOnly = false
    @State private var demoLightsOn = true
    @State private var expandedMenu = false
    @State private var dashboardVisible = true
    @State private var homeScrollOffset: CGFloat = 0
    @ScaledMetric(relativeTo: .largeTitle) private var largeHomeTitleSize: CGFloat = 34
    @ScaledMetric(relativeTo: .headline) private var compactHomeTitleSize: CGFloat = 17
    private var titleCollapse: CGFloat { min(1, max(0, homeScrollOffset / 56)) }
    @AppStorage("home-name") private var homeName = "My Home"

    var body: some View {
        NavigationStack {
                ZStack {
                    HomeWallpaper()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            Color.clear.frame(height: largeHomeTitleSize * 1.2).accessibilityHidden(true)
                            categories
                            HStack {
                                Text("Rooms").font(.title2.bold())
                                Spacer()
                                if !store.rooms.isEmpty {
                                    Text("\(store.rooms.count) \(store.rooms.count == 1 ? "room" : "rooms")").font(.subheadline).foregroundStyle((wallpaper.menuLuminance > 0.65 ? Color.black : Color.white).opacity(0.75))
                                }
                            }
                            if store.rooms.isEmpty {
                                dashboardRoomCard(name: "Bedroom 2", image: demoLightsOn ? .demoRoom : .demoRoomOff,
                                                  subtitle: "\(demoLightsOn ? 4 : 0) lights on",
                                                  isOn: demoLightsOn, identifier: "open-demo-room",
                                                  open: { showDemoRoom = true }, toggle: { demoLightsOn.toggle() })
                            }
                            ForEach(store.rooms) { room in
                                dashboardRoomCard(name: room.name,
                                                  image: room.isDemo ? DemoLightingRenderer.shared.image(for: room.fixtures, scene: room.demoScene) : store.image(for: room),
                                                  subtitle: "\(room.fixtures.filter(\.isOn).count) lights on",
                                                  isOn: room.fixtures.contains(where: \.isOn), identifier: "saved-room-\(room.name)",
                                                  open: { selectedRoom = room },
                                                  toggle: { store.setRoomLights(room.id, isOn: !room.fixtures.contains(where: \.isOn)) })
                                    .contextMenu { Button("Remove Room", systemImage: "trash", role: .destructive) { store.remove(room) } }
                            }


                        }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 32)
                    }
                    .safeAreaPadding(.top, 44)
                    .scrollIndicators(.hidden)
                    .accessibilityIdentifier("home-room-scroll")
                    .onScrollGeometryChange(for: CGFloat.self) { geometry in
                        max(0, geometry.contentOffset.y + geometry.contentInsets.top)
                    } action: { _, offset in
                        if expandedMenu && abs(homeScrollOffset - offset) > 1 { expandedMenu = false }
                        homeScrollOffset = offset
                    }
                    .onScrollPhaseChange { _, phase in
                        if expandedMenu && (phase == .tracking || phase == .interacting) {
                            expandedMenu = false
                        }
                    }
                    .companionScrollEdge()
                    .mask {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 44)
                            LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom).frame(height: 10)
                            Color.white
                        }
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
                .foregroundStyle(wallpaper.menuLuminance > 0.65 ? Color.black : Color.white)
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .onAppear { dashboardVisible = true }
                .onDisappear { dashboardVisible = false; expandedMenu = false }
                .navigationDestination(isPresented: $showDemoRoom) { HomeRoomView(initialLightsOn: demoLightsOn) }
                .navigationDestination(item: $selectedRoom) { room in HomeRoomView(room: room, image: store.image(for: room)) }
        }
                .overlay(alignment: .topTrailing) {
                    if dashboardVisible && selectedRoom == nil && !showDemoRoom {
                        ZStack(alignment: .topTrailing) {
                        Text(homeName)
                            .font(.system(size: largeHomeTitleSize + (compactHomeTitleSize - largeHomeTitleSize) * titleCollapse, weight: .bold))
                            .foregroundStyle(wallpaper.menuLuminance > 0.65 ? Color.black : Color.white)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .leading)
                            .padding(.leading, 20).padding(.trailing, 132)
                            .offset(y: 56 * (1 - titleCollapse))
                            .allowsHitTesting(false)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("home-title")
                            .accessibilityValue(titleCollapse >= 0.98 ? "Compact" : "Expanded")
                            .zIndex(-1)
                    if #available(iOS 26, *) {
                        ZStack(alignment: .topTrailing) {
                            if expandedMenu {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { withAnimation { expandedMenu = false } }
                                    .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in expandedMenu = false })
                            }
                            HomeClearGlassToolbar(expanded: $expandedMenu, rooms: store.rooms, overScrollingContent: homeScrollOffset > 1,
                                add: { captureRoute = CaptureRoute(demo: false) },
                                settings: { showsSettings = true },
                                open: { selectedRoom = $0 }, demo: { showDemoRoom = true })
                                .padding(.trailing, 16)
                        }
                    } else {
                        HStack(spacing: 16) {
                            Button { captureRoute = CaptureRoute(demo: false) } label: { Image(systemName: "plus") }
                            Menu {
                                Button("Home Settings") { showsSettings = true }
                                ForEach(store.rooms) { room in Button(room.name) { selectedRoom = room } }
                            } label: { Image(systemName: "ellipsis") }
                        }.padding(16).background(.ultraThinMaterial, in: Capsule())
                    }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                }
        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
            if expandedMenu { expandedMenu = false }
        })
        .fullScreenCover(item: $captureRoute) { route in RoomCreationView(demo: route.demo).environmentObject(store) }
        .sheet(isPresented: $lightsOnly) {
            NavigationStack {
                Group {
                    if store.rooms.isEmpty { HomeRoomView(initialLightsOn: demoLightsOn) }
                    else {
                        List {
                            ForEach(store.rooms) { room in
                                Section(room.name) {
                                    ForEach(room.fixtures) { light in
                                        Button { store.toggleLight(roomID: room.id, fixtureID: light.id) } label: {
                                            HStack {
                                                Label(light.name, systemImage: "lightbulb.fill")
                                                Spacer()
                                                Text(light.isOn ? "On" : "Off").foregroundStyle(.secondary)
                                            }
                                        }.tint(.primary)
                                    }
                                }
                            }
                        }.navigationTitle("Lights")
                    }
                }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { lightsOnly = false } } }
            }
        }
        .sheet(isPresented: $showsSettings) { HomeSettingsView() }

        .alert("Couldn’t save changes", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }

    private var categories: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                Button { lightsOnly.toggle() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "lightbulb.fill").font(.system(size: 22)).foregroundStyle(.yellow)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Lights").font(.system(size: 17, weight: .regular))
                            Text("\(store.rooms.isEmpty ? (demoLightsOn ? 4 : 0) : store.rooms.flatMap(\.fixtures).filter(\.isOn).count) On")
                                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    .padding(.horizontal, 14).frame(height: 56)
                    .background(.black.opacity(lightsOnly ? 0.38 : 0.22), in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("lights-category")
                Button { showsSettings = true } label: {
                    Label("HomeView", systemImage: "display")
                        .font(.system(size: 17, weight: .regular))
                        .padding(.horizontal, 15).frame(height: 56)
                        .background(.black.opacity(0.22), in: Capsule())
                }.buttonStyle(.plain)
            }.foregroundStyle(.white)
        }.scrollIndicators(.hidden)
    }
    private func dashboardRoomCard(name: String, image: UIImage?, subtitle: String, isOn: Bool,
                                   identifier: String, open: @escaping () -> Void, toggle: @escaping () -> Void) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: open) {
                roomCard(name: name, image: image, subtitle: subtitle)
            }
            .buttonStyle(.plain).accessibilityIdentifier(identifier)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(subtitle). Open room photo")
            Button(action: toggle) {
                Image(systemName: isOn ? "lightbulb.fill" : "lightbulb")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(isOn ? Color.yellow : Color.white)
                    .frame(width: 44, height: 44).companionGlass(cornerRadius: 22, clear: true)
            }.buttonStyle(.plain).padding(14)
                .accessibilityLabel("Turn all lights \(isOn ? "off" : "on") in \(name)")
                .accessibilityValue(isOn ? "On" : "Off")
                .accessibilityIdentifier("dashboard-toggle-\(identifier)")
        }
    }
    private func roomCard(name: String, image: UIImage?, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().frame(height: 210).clipped()
                }
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.title3.bold())
                        Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer(minLength: 58)
                }.padding(17)
            }.frame(height: 210)
        }.frame(maxWidth: .infinity).frame(height: 210)
            .foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 23))
            .contentShape(RoundedRectangle(cornerRadius: 23))
            .accessibilityLabel("\(name), \(subtitle). Open room photo")
    }
}

struct HomeRoomView: View {
    @EnvironmentObject private var store: RoomStore
    @StateObject private var draft: RoomDraft
    private let savedRoom: SavedRoom?
    @State private var editing = false
    @State private var renderedImage: UIImage?
    init(room: SavedRoom? = nil, image: UIImage? = nil, initialLightsOn: Bool = true) {
        savedRoom = room
        let draft = RoomDraft(room: room, image: image)
        if room == nil { draft.usePhoto(.demoRoom, demo: true); draft.name = "Bedroom 2"; draft.setAll(initialLightsOn) }
        _draft = StateObject(wrappedValue: draft)
    }
    var body: some View {
        ZStack {
            HomeWallpaper()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Label("\(draft.fixtures.filter(\.isOn).count) Lights On", systemImage: "lightbulb.fill").font(.subheadline.weight(.semibold))
                        Spacer()
                        Button { editing = true } label: { Label("Map Lights", systemImage: "link") }
                            .font(.subheadline.weight(.semibold)).buttonStyle(.bordered).tint(.white)
                            .accessibilityIdentifier("edit-room-mapping")
                    }
                    PhotoCanvas(draft: draft, mode: .mapping, displayedImage: renderedImage, showsAllLightsControl: true)
                        .aspectRatio(draft.image.map { $0.size.width / $0.size.height } ?? 1.3, contentMode: .fit)
                    Text("Lights").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(Array(draft.fixtures.enumerated()), id: \.element.id) { index, light in
                            lightTile(light, index: index)
                        }
                    }
                }.padding(20).padding(.bottom, 20)
            }.scrollIndicators(.hidden)
        }.foregroundStyle(.white).navigationTitle(draft.name).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar).toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) { Text(draft.name).font(.headline).foregroundStyle(.white) }
                ToolbarItem(placement: .topBarTrailing) { Button { editing = true } label: { Image(systemName: "ellipsis") }.tint(.white).accessibilityLabel("Edit room") } }
            .onAppear { updatePreview() }
            .onChange(of: draft.fixtures) { _, _ in
                updatePreview()
                if savedRoom != nil {
                    do { try store.save(draft, name: draft.name, showOnHomeView: draft.showOnHomeView) }
                    catch { store.errorMessage = error.localizedDescription }
                }
            }
            .sheet(isPresented: $editing, onDismiss: {
                if let room = store.rooms.first(where: { $0.id == draft.id }) { draft.fixtures = room.fixtures; draft.name = room.name }
            }) {
                if let savedRoom { RoomCreationView(room: store.rooms.first(where: { $0.id == savedRoom.id }) ?? savedRoom, image: store.image(for: savedRoom)).environmentObject(store) }
                else { RoomCreationView(demo: true).environmentObject(store) }
            }
    }
    private func lightTile(_ light: FixtureMark, index: Int) -> some View {
        Button { draft.tapFixture(light.id) } label: {
            HStack(spacing: 10) {
                Image(systemName: index == 0 ? "lightbulb.fill" : (draft.demoScene == "bathroom-one" ? "lamp.wall.fill" : "lamp.table.fill"))
                    .font(.title3).foregroundStyle(light.isOn ? Color.white : Color.yellow)
                    .frame(width: 36, height: 36)
                    .background(light.isOn ? Color.yellow : Color.white.opacity(0.08), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(light.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(light.isOn ? "On" : "Off").font(.caption).opacity(0.6)
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, minHeight: 60, alignment: .leading).padding(12)
                .foregroundStyle(light.isOn ? Color.black : Color.white)
                .background(light.isOn ? Color.white.opacity(0.94) : Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 19))
        }.buttonStyle(.plain).accessibilityIdentifier("room-light-\(index)")
            .accessibilityValue(light.isOn ? "On" : "Off")
    }
    private func updatePreview() { renderedImage = draft.isDemo ? DemoLightingRenderer.shared.image(for: draft.fixtures, scene: draft.demoScene) : draft.image }
}


struct WallpaperSurface: View {
    let preset: HomeWallpaperPreset
    var photo: UIImage?
    var blurred = false
    var body: some View {
        GeometryReader { geometry in
            Group {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped().blur(radius: blurred ? 8 : 0, opaque: true)
                        .scaleEffect(blurred ? 1.045 : 1)
                }
                else {
                    switch preset {
                    case .meadow: Image("HomeMeadow").resizable().scaledToFill()
                    case .sky: LinearGradient(colors: [Color(red: 0.48, green: 0.68, blue: 0.81), Color(red: 0.82, green: 0.85, blue: 0.82), Color(red: 0.64, green: 0.68, blue: 0.73)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    case .stone:
                        ZStack {
                            Color(red: 0.76, green: 0.77, blue: 0.78)
                            Rectangle().fill(Color(red: 0.48, green: 0.63, blue: 0.81)).rotationEffect(.degrees(-36)).offset(x: -geometry.size.width * 0.35, y: -geometry.size.height * 0.35)
                            LinearGradient(colors: [.clear, Color(red: 0.44, green: 0.43, blue: 0.53)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                    case .glow: LinearGradient(colors: [Color(red: 0.86, green: 0.66, blue: 0.65), Color(red: 0.81, green: 0.67, blue: 0.77), Color(red: 0.50, green: 0.58, blue: 0.87)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
    }
}

private struct WallpaperPreviewChoice: Identifiable {
    let id = UUID()
    var preset: HomeWallpaperPreset
    var photo: UIImage?
    var blurred = false
}

struct HomeSettingsView: View {
    @AppStorage("home-name") private var homeName = "My Home"
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var wallpaper: HomeWallpaperStore
    @State private var cameraOpen = false
    @State private var capturedPhoto: UIImage?
    @State private var preview: WallpaperPreviewChoice?
    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { TextField("My Home", text: $homeName) }
                Section("Home Wallpaper") {
                    Button("Take Photo…") { cameraOpen = true }.accessibilityIdentifier("wallpaper-camera")
                    NavigationLink {
                        WallpaperChooserView()
                    } label: { Text("Choose from Existing").foregroundStyle(.primary) }
                        .accessibilityIdentifier("choose-wallpaper")
                    HStack {
                        Spacer()
                        Button { preview = WallpaperPreviewChoice(preset: wallpaper.preset, photo: wallpaper.photo, blurred: wallpaper.blurred) } label: {
                            WallpaperSurface(preset: wallpaper.preset, photo: wallpaper.photo, blurred: wallpaper.blurred).frame(width: 112, height: 240)
                        }.buttonStyle(.plain).accessibilityLabel("Preview current wallpaper").accessibilityValue(wallpaper.photo == nil ? wallpaper.preset.title : (wallpaper.blurred ? "Custom photo, blurred" : "Custom photo"))
                        Spacer()
                    }.padding(.vertical, 14)
                }
                Section("HomeView") {
                    Label("Rooms saved on this iPhone", systemImage: "iphone")
                    Text("Automatic display preferences are saved with your rooms. HomeView sync hasn’t been connected yet.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Accessories") { Text("All light controls and identification blinks are simulated in this prototype.").foregroundStyle(.secondary) }
            }.navigationTitle("Home Settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.tint(.primary).accessibilityLabel("Close Home Settings")
                } }
        }
        .fullScreenCover(isPresented: $cameraOpen, onDismiss: {
            if let capturedPhoto {
                preview = WallpaperPreviewChoice(preset: .meadow, photo: capturedPhoto)
                self.capturedPhoto = nil
            }
        }) {
            CaptureView { image, _ in capturedPhoto = image; cameraOpen = false } cancel: { cameraOpen = false }
        }
        .fullScreenCover(item: $preview) { choice in WallpaperPreviewView(preset: choice.preset, photo: choice.photo, initiallyBlurred: choice.blurred) }
    }
}

private struct WallpaperChooserView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var preview: WallpaperPreviewChoice?
    @State private var wallpaperConfirmed = false
    var body: some View {
        Form {
            Section("Home Wallpaper") {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(HomeWallpaperPreset.allCases) { preset in
                            Button { preview = WallpaperPreviewChoice(preset: preset) } label: {
                                WallpaperSurface(preset: preset).frame(width: 92, height: 205).clipShape(RoundedRectangle(cornerRadius: 5))
                            }.buttonStyle(.plain).accessibilityLabel(preset.title).accessibilityIdentifier("wallpaper-\(preset.rawValue)")
                        }
                    }.padding(.vertical, 12)
                }.scrollIndicators(.hidden)
            }
            Section("Photos") {
                RoomPhotoImportButton { image in preview = WallpaperPreviewChoice(preset: .meadow, photo: image) } label: {
                    HStack {
                        Label("Choose Photo", systemImage: "photo.on.rectangle")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }.foregroundStyle(.primary)
                }.accessibilityIdentifier("wallpaper-import")
            }
        }.navigationTitle("Choose Wallpaper").navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $preview, onDismiss: {
                if wallpaperConfirmed { wallpaperConfirmed = false; dismiss() }
            }) { choice in
                WallpaperPreviewView(preset: choice.preset, photo: choice.photo, initiallyBlurred: choice.blurred) {
                    wallpaperConfirmed = true
                }
            }
    }
}

private struct WallpaperPreviewView: View {
    let preset: HomeWallpaperPreset
    var photo: UIImage?
    private let onSet: (() -> Void)?
    @EnvironmentObject private var wallpaper: HomeWallpaperStore
    @Environment(\.dismiss) private var dismiss
    @State private var blurred: Bool
    @State private var errorMessage: String?

    init(preset: HomeWallpaperPreset, photo: UIImage?, initiallyBlurred: Bool = false, onSet: (() -> Void)? = nil) {
        self.preset = preset
        self.photo = photo
        self.onSet = onSet
        _blurred = State(initialValue: photo != nil && initiallyBlurred)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            WallpaperSurface(preset: preset, photo: photo, blurred: blurred).ignoresSafeArea()
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 27, weight: .regular))
                        .foregroundStyle(.primary).frame(width: 56, height: 56)
                        .companionGlass(cornerRadius: 28, clear: true)
                }.accessibilityLabel("Cancel wallpaper preview")
                Spacer()
                if photo != nil {
                    Button { withAnimation(.easeInOut(duration: 0.2)) { blurred.toggle() } } label: {
                        Image(systemName: "drop.fill").font(.system(size: 24))
                            .foregroundStyle(blurred ? Color.white : Color.primary).frame(width: 56, height: 56)
                            .background {
                                if blurred { Circle().fill(.orange) }
                                else { Circle().fill(.clear).companionGlass(cornerRadius: 28, clear: true) }
                            }
                    }
                    .accessibilityLabel("Blur wallpaper")
                    .accessibilityValue(blurred ? "On" : "Off")
                    .accessibilityIdentifier("wallpaper-blur")
                    Spacer()
                }
                Button {
                    do { try wallpaper.apply(preset: preset, image: photo, blurred: blurred); onSet?(); dismiss() }
                    catch { errorMessage = "The wallpaper couldn’t be saved. Please try again." }
                } label: {
                    Image(systemName: "checkmark").font(.system(size: 27, weight: .regular)).foregroundStyle(.white)
                        .frame(width: 56, height: 56).background(.orange, in: Circle())
                }.accessibilityLabel("Set wallpaper").accessibilityIdentifier("set-wallpaper")
            }.buttonStyle(.plain).padding(.horizontal, 26).padding(.bottom, 18)
        }.ignoresSafeArea(.container, edges: .bottom).statusBarHidden()
            .alert("Couldn’t save wallpaper", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
    }
}


@available(iOS 26, *)
private struct HomeClearGlassToolbar: View {
    @EnvironmentObject private var wallpaper: HomeWallpaperStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var expanded: Bool
    let rooms: [SavedRoom]
    let overScrollingContent: Bool
    let add: () -> Void
    let settings: () -> Void
    let open: (SavedRoom) -> Void
    let demo: () -> Void
    @Namespace private var glassNamespace
    @State private var actionTask: Task<Void, Never>?
    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.28) }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                if expanded {
                    VStack(spacing: 0) {
                        row("Home Settings", symbol: "gear", action: settings)
                        if rooms.isEmpty { row("Bedroom 2", symbol: "bed.double", action: demo) }
                        ForEach(rooms) { room in row(room.name, symbol: "bed.double") { open(room) } }
                    }
                    .frame(width: 210).padding(.horizontal, 16).padding(.vertical, 4)
                    .foregroundStyle(.primary)
                    .glassEffect(.regular, in: .rect(cornerRadius: 26))
                    .glassEffectID("home-toolbar", in: glassNamespace)
                    .glassEffectTransition(.matchedGeometry)
                    .offset(y: 18)
                    .accessibilityIdentifier("expanded-home-menu")
                } else {
                    HStack(spacing: 12) {
                        Button(action: add) {
                            Image(systemName: "plus").font(.system(size: 23, weight: .regular))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Add Room").accessibilityIdentifier("toolbar-add-room")
                        Button { expanded = true } label: {
                            Image(systemName: "ellipsis").font(.system(size: 20, weight: .regular))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Rooms and Home Settings").accessibilityIdentifier("home-toolbar-menu").accessibilityValue("Closed")
                    }
                    .padding(.horizontal, 4)
                    .homeGlassForeground(adaptive: overScrollingContent, lightWallpaper: wallpaper.menuLuminance > 0.65)
                    .glassEffect((overScrollingContent ? Glass.regular : Glass.clear).interactive(), in: .capsule)
                    .glassEffectID("home-toolbar", in: glassNamespace)
                    .glassEffectTransition(.matchedGeometry)
                }
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: true)
        .animation(motion, value: expanded)
        .onChange(of: expanded) { _, value in if value { actionTask?.cancel() } }
        .onDisappear { actionTask?.cancel() }
    }

    private func row(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            expanded = false
            actionTask?.cancel()
            actionTask = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 240)) } catch { return }
                guard !Task.isCancelled, !expanded else { return }
                action()
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 20)).frame(width: 26, height: 28)
                Text(title).font(.body).lineLimit(1)
                Spacer(minLength: 0)
            }.frame(height: 44).contentShape(Rectangle())
        }
    }
}

private extension View {
    @ViewBuilder func homeGlassForeground(adaptive: Bool, lightWallpaper: Bool) -> some View {
        if adaptive { self.foregroundStyle(.primary) }
        else { self.foregroundStyle(lightWallpaper ? Color.black : Color.white) }
    }

    @ViewBuilder func companionScrollEdge() -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectStyle(.soft, for: .top) }
        else { self }
    }
}
