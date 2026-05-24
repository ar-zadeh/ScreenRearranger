import SwiftUI
import PhotosUI

struct SessionView: View {
    let client: MacClient
    let onDisconnect: () -> Void

    @State private var displays: [DisplayInfo] = []
    @State private var isStarting = false
    @State private var sessionActive = false
    @State private var photoItem: PhotosPickerItem?
    @State private var detected: [DetectedDisplay]?
    @State private var errorMessage: String?
    @State private var isProcessingPhoto = false
    @State private var capturedImage: UIImage?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if !sessionActive {
                    idleSection
                } else {
                    activeSection
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }
            }
            .padding()
        }
        .navigationTitle("Screen Rearrange")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(isPresented: Binding(
            get: { detected != nil && capturedImage != nil },
            set: { if !$0 { detected = nil; capturedImage = nil } }
        )) {
            if let detected, let capturedImage {
                CornerAdjustmentView(image: capturedImage, detected: detected, displays: displays, client: client)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Disconnect", role: .destructive) {
                    Task { try? await client.stop() }
                    onDisconnect()
                }
            }
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            handlePhoto(item)
        }
    }

    // MARK: - Subviews

    private var idleSection: some View {
        VStack(spacing: 20) {
            Image(systemName: "display.2")
                .font(.system(size: 72))
                .foregroundStyle(.blue)

            VStack(spacing: 6) {
                Text("Ready to Rearrange")
                    .font(.title2).fontWeight(.semibold)
                Text("Tap Start to fill each screen with a distinct color, then photograph them with your Meta glasses.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            Button {
                startSession()
            } label: {
                Label(isStarting ? "Starting…" : "Start", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isStarting)
            .controlSize(.large)
        }
    }

    private var activeSection: some View {
        VStack(spacing: 20) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 72))
                .foregroundStyle(.blue)

            VStack(spacing: 6) {
                Text("Screens are showing colors")
                    .font(.title2).fontWeight(.semibold)
                Text("Use your Meta glasses to photograph all the screens, then import the photo below.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            // Color legend
            displayColorLegend

            if isProcessingPhoto {
                ProgressView("Analyzing photo…")
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Import Photo from Glasses", systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            Button("Cancel Session", role: .destructive) {
                Task { try? await client.stop() }
                sessionActive = false
                displays = []
                photoItem = nil
            }
            .controlSize(.large)
        }
    }

    private var displayColorLegend: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Screen colors:")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(displays) { info in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hex: info.colorHex))
                        .frame(width: 24, height: 16)
                    Text(info.isPrimary ? "\(info.colorName.capitalized) (primary)" : info.colorName.capitalized)
                        .font(.caption)
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Actions

    private func startSession() {
        isStarting = true
        errorMessage = nil
        Task {
            do {
                let response = try await client.start()
                await MainActor.run {
                    displays = response.displays
                    sessionActive = true
                    isStarting = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isStarting = false
                }
            }
        }
    }

    private func handlePhoto(_ item: PhotosPickerItem) {
        isProcessingPhoto = true
        errorMessage = nil
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    throw AnalysisError.loadFailed
                }
                let knownColors = displays.map { $0.colorName }
                let result = ImageAnalyzer().analyze(image, knownColors: knownColors)
                await MainActor.run {
                    isProcessingPhoto = false
                    if result.isEmpty {
                        errorMessage = "No screen colors detected. Make sure the photo shows all colored screens clearly and is well-lit."
                        photoItem = nil
                    } else {
                        capturedImage = image
                        detected = result
                    }
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isProcessingPhoto = false
                    photoItem = nil
                }
            }
        }
    }

    enum AnalysisError: LocalizedError {
        case loadFailed
        var errorDescription: String? { "Could not load the selected photo." }
    }
}

// MARK: - Color hex helper

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: .init(charactersIn: "#"))
        var rgb: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&rgb)
        self.init(
            red:   Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8)  & 0xFF) / 255,
            blue:  Double( rgb        & 0xFF) / 255
        )
    }
}
