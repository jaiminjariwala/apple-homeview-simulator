import SwiftUI

struct RoomCreationView: View {
    enum Stage { case capture, marking, mapping }
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: RoomStore
    @StateObject private var draft: RoomDraft
    @State private var stage: Stage
    @State private var preparing = false
    @State private var showsFinish = false
    @State private var preparationError: String?
    @State private var renderedImage: UIImage?
    private let editingExisting: Bool

    init(demo: Bool = false, room: SavedRoom? = nil, image: UIImage? = nil) {
        let draft = RoomDraft(room: room, image: image)
        if demo { draft.usePhoto(.demoRoom, demo: true); draft.name = "Bedroom 1" }
        _draft = StateObject(wrappedValue: draft)
        _stage = State(initialValue: room != nil ? .mapping : demo ? .marking : .capture)
        editingExisting = room != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.companionPaper.ignoresSafeArea()
                switch stage {
                case .capture:
                    CaptureView { image, demo in
                        draft.usePhoto(image, demo: demo)
                        if demo { draft.name = "Bedroom 1" }
                        stage = .marking
                    } cancel: { dismiss() }
                case .marking: markingView
                case .mapping: mappingView
                }
                if preparing {
                    Color.black.opacity(0.3).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.large)
                        Text("Preparing your preview").font(.headline)
                        Text("Optimizing the photo and keeping your fixture marks.").font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }.padding(28).companionGlass().padding(35)
                }
            }
            .navigationTitle(stage == .marking ? "Mark your lights" : stage == .mapping ? draft.name : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(stage == .capture ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                if stage != .capture {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            if stage == .mapping && !editingExisting { stage = .marking }
                            else if stage == .marking && !editingExisting { stage = .capture }
                            else { dismiss() }
                        } label: { Image(systemName: stage == .mapping && editingExisting ? "xmark" : "chevron.left") }
                            .accessibilityLabel(editingExisting ? "Close room" : "Back")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if stage == .marking {
                            Button { draft.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!draft.canUndo).accessibilityLabel("Undo mark")
                        } else {
                            Button { showsFinish = true } label: { Image(systemName: "checkmark").fontWeight(.semibold) }
                                .accessibilityLabel("Finish room setup").accessibilityIdentifier("finish-mapping")
                        }
                    }
                }
            }
            .sheet(isPresented: $showsFinish) {
                FinishRoomSheet(draft: draft) { showsFinish = false; dismiss() }.environmentObject(store)
            }
            .alert("Couldn’t prepare the photo", isPresented: Binding(get: { preparationError != nil }, set: { if !$0 { preparationError = nil } })) {
                Button("OK") { preparationError = nil }
            } message: { Text(preparationError ?? "") }
        }
        .foregroundStyle(.primary)
        .interactiveDismissDisabled(preparing)
    }

    private var markingView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(draft.isDemo ? "Start with the suggested demo marks. Add, move, or rename any light." : "Tap small lights. Draw a circle around a light strip or a larger fixture.")
                    .font(.subheadline).foregroundStyle(.secondary)
                PhotoCanvas(draft: draft, mode: .marking)
                    .aspectRatio(draft.image.map { $0.size.width / $0.size.height } ?? 1.3, contentMode: .fit)
                HStack {
                    Text("\(draft.fixtures.count) lights marked").font(.headline)
                    Spacer()
                    if draft.fixtures.isEmpty { Text("Tap the photo to begin").font(.caption).foregroundStyle(.secondary) }
                }
                ForEach($draft.fixtures) { $fixture in
                    HStack(spacing: 12) {
                        Image(systemName: "lightbulb").foregroundStyle(Color.companionAccent)
                        TextField("Light name", text: $fixture.name).textInputAutocapitalization(.words)
                            .accessibilityIdentifier("fixture-name-\(fixture.id)")
                        Button(role: .destructive) { draft.removeMark(fixture.id) } label: { Image(systemName: "minus.circle") }
                            .accessibilityLabel("Remove \(fixture.name)")
                    }.padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
                Button {
                    preparing = true
                    Task {
                        defer { preparing = false }
                        do { try await draft.preparePhoto(); updatePreview(); stage = .mapping }
                        catch { preparationError = error.localizedDescription }
                    }
                } label: {
                    Text("Continue to mapping").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .disabled(draft.fixtures.isEmpty || preparing).accessibilityIdentifier("continue-to-mapping")
            }.padding(20)
        }.scrollDismissesKeyboard(.interactively)
    }

    private var mappingView: some View {
        VStack(spacing: 14) {
            HStack {
                Label(draft.isDemo ? "Interactive demo preview" : "Photo mapping preview", systemImage: "viewfinder")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Button { stage = .marking } label: { Image(systemName: "pencil") }.accessibilityLabel("Edit fixture marks")
            }.padding(.horizontal, 22).padding(.top, 8)
            PhotoCanvas(draft: draft, mode: .mapping, displayedImage: renderedImage, showsAllLightsControl: true)
                .padding(.horizontal, 14)
                .aspectRatio(draft.image.map { $0.size.width / $0.size.height } ?? 1.3, contentMode: .fit)
            HStack(spacing: 12) {
                Spacer()
                Text("\(draft.linkedCount)/\(draft.fixtures.count) linked").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.horizontal, 22)
            Spacer(minLength: 0)
            mappingTray
        }
        .onAppear { updatePreview() }
        .onChange(of: draft.fixtures) { _, _ in updatePreview() }
    }

    private var mappingTray: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Match your lights").font(.headline)
                Spacer()
                Text("SIMULATED").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1).foregroundStyle(.secondary)
            }.padding(.horizontal, 20)
            Text(draft.message ?? "Tap a light to simulate a blink. Drag it to a fixture marker, or tap the marker next.")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(minHeight: 30, alignment: .topLeading).padding(.horizontal, 20)
                .accessibilityIdentifier("mapping-feedback")
            ScrollView(.horizontal) {
                HStack(spacing: 11) {
                    ForEach(Array(SimulatedLight.samples.enumerated()), id: \.element.id) { index, light in
                        let linked = draft.fixtures.first(where: { $0.accessoryID == light.id })
                        Button { draft.identify(light) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: light.symbol).font(.title3)
                                        .symbolEffect(.pulse, value: draft.identifying == light.id)
                                    Spacer(minLength: 8)
                                    if linked != nil { Image(systemName: "checkmark.circle.fill").font(.caption) }
                                }
                                Text(light.name).font(.subheadline.weight(.semibold))
                                Text(linked?.name ?? "Tap to blink").font(.caption2).lineLimit(1).foregroundStyle(.secondary)
                            }
                            .frame(width: 118, alignment: .leading).padding(15)
                            .background(draft.selectedAccessory == light.id ? Color.companionAccent.opacity(0.20) : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 21))
                            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(draft.selectedAccessory == light.id ? Color.companionAccent : .white.opacity(0.08), lineWidth: 1.5) }
                        }.buttonStyle(.plain).onDrag { NSItemProvider(object: light.id.uuidString as NSString) }
                            .accessibilityIdentifier("accessory-\(index)")
                            .accessibilityLabel("\(light.name), simulate blink")
                    }
                }.padding(.horizontal, 20)
            }.scrollIndicators(.hidden)
            Text(draft.isDemo ? "You can finish with unlinked lights." : "You can skip unlinked lights. Photo relighting isn’t connected in this prototype.")
                .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 20)
        }
        .padding(.top, 20).padding(.bottom, 14).frame(maxWidth: .infinity)
        .companionGlass(cornerRadius: 30).padding(.horizontal, 8).padding(.bottom, 5)
    }

    private func updatePreview() {
        renderedImage = draft.isDemo ? DemoLightingRenderer.shared.image(for: draft.fixtures) : draft.image
    }
}

private struct FinishRoomSheet: View {
    @ObservedObject var draft: RoomDraft
    @EnvironmentObject private var store: RoomStore
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saveError: String?
    private var validName: Bool { !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("Room name") {
                    TextField("Bedroom 1", text: $draft.name).textInputAutocapitalization(.words)
                        .submitLabel(.done).accessibilityIdentifier("room-name")
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(["Bedroom 1", "Bedroom 2", "Bathroom", "Kitchen", "Living Room"], id: \.self) { name in
                                Button(name) { draft.name = name }.buttonStyle(.bordered)
                            }
                        }
                    }.scrollIndicators(.hidden)
                }
                Section {
                    Toggle("Automatically show on HomeView", isOn: $draft.showOnHomeView)
                        .accessibilityIdentifier("automatic-homeview")
                } footer: {
                    Text("Your preference is saved. A HomeView connection hasn’t been added yet, so this room stays on your iPhone for now.")
                }
                Section {
                    Label("\(draft.linkedCount) of \(draft.fixtures.count) lights linked", systemImage: "link")
                    if draft.linkedCount < draft.fixtures.count {
                        Text("Unlinked fixtures are kept. You can map them later.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Finish room").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save() }.fontWeight(.semibold).disabled(!validName).accessibilityIdentifier("save-room")
                }
            }
            .alert("Couldn’t save room", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK") { saveError = nil }
            } message: { Text(saveError ?? "") }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    private func save() {
        do { try store.save(draft, name: draft.name, showOnHomeView: draft.showOnHomeView); saved() }
        catch { saveError = "Please try again. \(error.localizedDescription)" }
    }
}
