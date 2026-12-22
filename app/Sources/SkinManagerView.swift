// In-App Minecraft Skin Uploader (Photos & Files -> Mojang Minecraft Services API).
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct SkinManagerView: View {
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pickedPNG: Data?
    @State private var previewImage: UIImage?
    @State private var variant: String = "classic" // "classic" (Steve) or "slim" (Alex)
    @State private var uploading = false
    @State private var statusText: String?
    @State private var showFileImporter = false

    private var accountName: String { Account.shared.name ?? "Not signed in" }
    private var isSignedIn: Bool { Account.shared.minecraftToken != nil }

    var body: some View {
        List {
            Section("Current Profile") {
                HStack(spacing: 14) {
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        PlayerAvatarView(identifier: Account.shared.uuid ?? accountName, size: 56)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(accountName).font(.headline)
                        Text(isSignedIn ? "Ready to upload skin to Mojang" : "Sign in to your Microsoft account first")
                            .font(.caption)
                            .foregroundStyle(isSignedIn ? .secondary : .orange)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Choose Skin (.png)") {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label("Pick Skin from Photos", systemImage: "photo.on.rectangle")
                        .foregroundStyle(Brand.orange)
                }
                .onChange(of: selectedPhoto) { item in
                    guard let item else { return }
                    Task {
                        if let raw = try? await item.loadTransferable(type: Data.self),
                           let uiImg = UIImage(data: raw),
                           let png = uiImg.pngData() {
                            await MainActor.run {
                                pickedPNG = png
                                previewImage = uiImg
                                statusText = "Skin loaded (\(Int(uiImg.size.width))×\(Int(uiImg.size.height)))."
                            }
                        }
                    }
                }

                Button {
                    showFileImporter = true
                } label: {
                    Label("Pick Skin (.png) from Files", systemImage: "folder")
                        .foregroundStyle(.cyan)
                }

                Picker("Arm Model", selection: $variant) {
                    Text("Classic (Steve)").tag("classic")
                    Text("Slim (Alex)").tag("slim")
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button {
                    Task { await uploadSkin() }
                } label: {
                    HStack {
                        Spacer()
                        if uploading {
                            ProgressView().padding(.trailing, 6)
                        }
                        Text(uploading ? "Uploading to Minecraft…" : "Apply Skin to Account")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .disabled(!isSignedIn || pickedPNG == nil || uploading)

                if let statusText {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Skins")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.png]) { result in
            if case .success(let url) = result {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                    pickedPNG = data
                    previewImage = img
                    statusText = "Loaded \(url.lastPathComponent) (\(Int(img.size.width))×\(Int(img.size.height)))."
                }
            }
        }
    }

    @MainActor
    private func uploadSkin() async {
        guard let token = Account.shared.minecraftToken, let png = pickedPNG else { return }
        uploading = true
        statusText = "Uploading skin to Mojang…"
        defer { uploading = false }

        let boundary = "CryoxideSkinBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()
        func append(_ s: String) { body.append(Data(s.utf8)) }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"variant\"\r\n\r\n")
        append("\(variant)\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"skin.png\"\r\n")
        append("Content-Type: image/png\r\n\r\n")
        body.append(png)
        append("\r\n--\(boundary)--\r\n")

        var req = URLRequest(url: URL(string: "https://api.minecraftservices.com/minecraft/profile/skins")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                statusText = "Skin updated! Rejoin your world or server to see it live."
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } else {
                statusText = "Mojang rejected skin (HTTP \(code)). Make sure it's a valid 64×64 or 64×32 PNG."
            }
        } catch {
            statusText = "Upload failed: \(error.localizedDescription)"
        }
    }
}
