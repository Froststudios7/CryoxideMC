// In-App Screenshot Gallery for CryoxideMC iOS (Documents/CryoxideMC/screenshots/).
import SwiftUI
import UIKit

struct GameScreenshot: Identifiable {
    let url: URL
    let name: String
    let date: Date
    var id: URL { url }
}

struct ScreenshotGalleryView: View {
    @State private var shots: [GameScreenshot] = []
    @State private var selected: GameScreenshot?
    @State private var statusText: String?

    private static let screenshotsDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/screenshots", isDirectory: true)
    }()

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let statusText {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }

                if shots.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 42))
                            .foregroundStyle(.secondary)
                        Text("No Screenshots Yet")
                            .font(.headline)
                        Text("Tap the Camera button in the in-game Mod Bar (or press F2) to capture screenshots of your worlds and shaders.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                    .padding(.horizontal, 24)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(shots) { shot in
                            Button {
                                selected = shot
                            } label: {
                                if let uiImg = UIImage(contentsOfFile: shot.url.path) {
                                    Image(uiImage: uiImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(height: 100)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle("Screenshots (\(shots.count))")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { shot in
            ScreenshotDetailSheet(shot: shot) {
                deleteShot(shot)
                selected = nil
            }
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.screenshotsDir, withIntermediateDirectories: true)
        let urls = (try? fm.contentsOfDirectory(at: Self.screenshotsDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        shots = urls
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .map { u in
                let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return GameScreenshot(url: u, name: u.lastPathComponent, date: d)
            }
            .sorted { $0.date > $1.date }
    }

    private func deleteShot(_ shot: GameScreenshot) {
        try? FileManager.default.removeItem(at: shot.url)
        refresh()
        statusText = "Deleted \(shot.name)."
    }
}

private struct ScreenshotDetailSheet: View {
    let shot: GameScreenshot
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var savedNote: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let uiImg = UIImage(contentsOfFile: shot.url.path) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding()
                }
                if let savedNote {
                    Text(savedNote).font(.caption).foregroundStyle(.green)
                }
                HStack(spacing: 14) {
                    ShareLink(item: shot.url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.orange)

                    Button {
                        if let uiImg = UIImage(contentsOfFile: shot.url.path) {
                            UIImageWriteToSavedPhotosAlbum(uiImg, nil, nil, nil)
                            CryoxideHaptics.tap()
                            savedNote = "Saved to Photos!"
                        }
                    } label: {
                        Label("Save to Photos", systemImage: "photo.badge.arrow.down")
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
            }
            .navigationTitle(shot.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
