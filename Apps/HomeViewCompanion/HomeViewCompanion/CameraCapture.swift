import SwiftUI
import UIKit
import AVFoundation
import PhotosUI

struct CaptureView: View {
    let captured: (UIImage, Bool) -> Void
    let cancel: () -> Void
    @State private var started = false
    @State private var cameraReady = false
    @State private var permissionDenied = false
    @State private var unavailable = false
    @State private var importError: String?

    var body: some View {
        Group {
            if cameraReady {
                NativeCameraPicker { image in captured(image, false) } cancel: { cancel() }
                    .ignoresSafeArea()
            } else if permissionDenied || unavailable {
                ContentUnavailableView {
                    Label(permissionDenied ? "Camera access is off" : "Camera unavailable", systemImage: "camera")
                } description: {
                    Text(permissionDenied ? "Allow camera access in iPhone Settings to take a photo." : "You can choose a photo instead.")
                } actions: {
                    if permissionDenied {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }.buttonStyle(.borderedProminent)
                    }
                    RoomPhotoImportButton { image in captured(image, false) } label: { Text("Choose Photo") }
                    Button("Cancel", action: cancel)
                }
            } else {
                Color(.systemBackground).overlay { ProgressView() }.ignoresSafeArea()
            }
        }
        .task {
            guard !started else { return }
            started = true
            #if targetEnvironment(simulator)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-use-sample-photo") {
                captured(.demoRoom, true)
                return
            }
            #endif
            do {
                if let image = try await SimulatorPhotoPicker.choose() { captured(image, false) }
                else { cancel() }
            } catch { if !Task.isCancelled { importError = "The Mac photo chooser isn’t responding. Please try again." } }
            #else
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else { unavailable = true; return }
            let authorized = await AVCaptureDevice.requestAccess(for: .video)
            if authorized { cameraReady = true }
            else { permissionDenied = true }
            #endif
        }
        .alert("Couldn’t open photo picker", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil; cancel() } })) {
            Button("OK") { importError = nil; cancel() }
        } message: { Text(importError ?? "") }
    }
}

private struct NativeCameraPicker: UIViewControllerRepresentable {
    let captured: (UIImage) -> Void
    let cancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .rear
        picker.cameraCaptureMode = .photo
        picker.showsCameraControls = true
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) { }
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: NativeCameraPicker
        init(parent: NativeCameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { parent.cancel(); return }
            parent.captured(image)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.cancel() }
    }
}

// Simulator deliberately asks a Mac-side helper for a native file chooser.
// Physical iPhones use the system Photos picker directly.
struct RoomPhotoImportButton<Label: View>: View {
    let selected: (UIImage) -> Void
    @ViewBuilder let label: () -> Label
    @State private var pickerItem: PhotosPickerItem?
    @State private var loading = false
    @State private var pickerTask: Task<Void, Never>?
    @State private var errorMessage: String?
    var body: some View {
        Group {
            #if targetEnvironment(simulator)
            Button {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ui-test-import-photo") { selected(.demoRoom); return }
                #endif
                loading = true
                pickerTask = Task {
                    defer { loading = false }
                    do { if let image = try await SimulatorPhotoPicker.choose() { selected(image) } }
                    catch { if !Task.isCancelled { errorMessage = "The Mac photo chooser isn’t responding. Please try again." } }
                }
            } label: { label() }
            #else
            PhotosPicker(selection: $pickerItem, matching: .images) { label() }
                .onChange(of: pickerItem) { _, item in
                    guard let item else { return }
                    loading = true
                    Task {
                        defer { loading = false; pickerItem = nil }
                        do {
                            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                            selected(image)
                        } catch { errorMessage = "That photo couldn’t be opened. Choose another image and try again." }
                    }
                }
            #endif
        }.disabled(loading)
            .onDisappear { pickerTask?.cancel(); pickerTask = nil }
            .overlay { if loading { ProgressView().allowsHitTesting(false) } }
            .alert("Couldn’t open photo", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
    }
}

#if targetEnvironment(simulator)
private enum SimulatorPhotoPicker {
    private static func request(_ path: String, id: UUID) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:49731/\(path)?id=\(id.uuidString)")!)
        request.setValue("homeview-companion", forHTTPHeaderField: "X-HomeView-Simulator")
        request.timeoutInterval = path == "pick" ? 600 : 5
        return request
    }
    private static func cancel(_ id: UUID) async {
        _ = try? await URLSession.shared.data(for: request("cancel", id: id))
    }
    static func choose() async throws -> UIImage? {
        let id = UUID()
        return try await withTaskCancellationHandler {
            do {
                let (data, response) = try await URLSession.shared.data(for: request("pick", id: id))
                guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if response.statusCode == 204 { return nil }
                guard response.statusCode == 200, let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                return image
            } catch {
                await cancel(id)
                throw error
            }
        } onCancel: {
            Task { await cancel(id) }
        }
    }
}
#endif
