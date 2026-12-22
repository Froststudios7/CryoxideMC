// CryoxideMC: interactive touch-controls layout editor accessible right from the Home Screen
// (before launching Minecraft) as well as from Settings. Drag any button anywhere on screen,
// resize it, toggle Sneak between Hold and Toggle, snap to grid, or reset to defaults.
import SwiftUI
import UIKit

struct ControlsEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var config = ControlsConfig.shared
    @State private var selected: ControlID? = .use
    @State private var snapToGrid = false
    @State private var dragStartCenters: [ControlID: CGPoint] = [:]
    @State private var showResetConfirm = false

    var body: some View {
        ZStack {
            // Minecraft-inspired horizon sky & terrain backdrop for realistic contrast preview.
            LinearGradient(
                colors: [
                    Color(red: 0.24, green: 0.44, blue: 0.72),
                    Color(red: 0.46, green: 0.67, blue: 0.88),
                    Color(red: 0.28, green: 0.46, blue: 0.24),
                    Color(red: 0.17, green: 0.28, blue: 0.15),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Optional snap grid overlay.
            if snapToGrid {
                Canvas { ctx, size in
                    let cols = 24
                    let rows = 14
                    var path = Path()
                    for c in 1..<cols {
                        let x = size.width * CGFloat(c) / CGFloat(cols)
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for r in 1..<rows {
                        let y = size.height * CGFloat(r) / CGFloat(rows)
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    ctx.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 1)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            // Crosshair + simulated hotbar reference so players don't cover them.
            VStack {
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                hotbarReference
                    .padding(.bottom, 12)
            }
            .allowsHitTesting(false)

            // Interactive drag canvas for every control.
            GeometryReader { geo in
                let safe = CGRect(origin: .zero, size: geo.size)
                ZStack {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { selected = nil }

                    ForEach(ControlID.allCases) { id in
                        let sz = config.size(for: id)
                        let pos = config.center(for: id, in: safe, viewSize: sz)
                        let isSelected = selected == id

                        controlPreview(id, size: sz)
                            .opacity(config.buttonOpacity)
                            .overlay(
                                RoundedRectangle(cornerRadius: id == .stick ? sz.width / 2 : 10, style: .continuous)
                                    .stroke(isSelected ? Brand.orange : Color.white.opacity(0.35),
                                            style: StrokeStyle(lineWidth: isSelected ? 3 : 1.2, dash: isSelected ? [] : [5, 4]))
                            )
                            .overlay(alignment: .bottom) {
                                Text(id.title)
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(isSelected ? Brand.orange : Color.black.opacity(0.72), in: Capsule())
                                    .offset(y: 16)
                                    .fixedSize()
                            }
                            .position(pos)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        if selected != id {
                                            selected = id
                                            UISelectionFeedbackGenerator().selectionChanged()
                                        }
                                        if dragStartCenters[id] == nil {
                                            dragStartCenters[id] = pos
                                        }
                                        let start = dragStartCenters[id] ?? pos
                                        let next = CGPoint(
                                            x: start.x + value.translation.width,
                                            y: start.y + value.translation.height
                                        )
                                        config.setCenter(next, for: id, in: safe, snapToGrid: snapToGrid)
                                    }
                                    .onEnded { _ in
                                        dragStartCenters[id] = nil
                                    }
                            )
                    }
                }
            }
            .padding(.top, 78)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            // Floating editor toolbar at top.
            VStack {
                topBar
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
        .confirmationDialog("Reset button layout?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Reset to Defaults", role: .destructive) {
                config.resetLayout()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Moves all touch buttons back to their default positions and sizes.")
        }
    }

    private var topBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Label("Done", systemImage: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Brand.orange, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Divider().frame(height: 22).background(Color.white.opacity(0.25))

                if let id = selected {
                    HStack(spacing: 8) {
                        Text(id.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Brand.orangeLight)
                        Slider(
                            value: Binding(
                                get: { config.placement(for: id).scale },
                                set: { config.setScale($0, for: id) }
                            ),
                            in: 0.7...1.5,
                            step: 0.05
                        )
                        .frame(width: 110)
                        .tint(Brand.orange)
                        Text("\(Int(config.placement(for: id).scale * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 38, alignment: .trailing)
                    }
                } else {
                    HStack(spacing: 8) {
                        Text("Opacity")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Slider(value: $config.buttonOpacity, in: 0.4...1.0, step: 0.05)
                            .frame(width: 100)
                            .tint(Brand.orange)
                        Text("\(Int(config.buttonOpacity * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 36, alignment: .trailing)
                    }
                }

                Divider().frame(height: 22).background(Color.white.opacity(0.25))

                // Sneak Hold / Toggle picker right inside the controls editor.
                HStack(spacing: 6) {
                    Text("Sneak:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Picker("Sneak Mode", selection: $config.sneakMode) {
                        ForEach(SneakMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 132)
                }

                Divider().frame(height: 22).background(Color.white.opacity(0.25))

                Button {
                    snapToGrid.toggle()
                } label: {
                    Label("Grid", systemImage: "grid")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(snapToGrid ? Brand.orange.opacity(0.85) : Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    showResetConfirm = true
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }

    @ViewBuilder
    private func controlPreview(_ id: ControlID, size: CGSize) -> some View {
        switch id {
        case .stick:
            ZStack {
                Image(uiImage: PixelArt.stickBase(32))
                    .resizable()
                    .interpolation(.none)
                Image(uiImage: PixelArt.knob(13, sprinting: false))
                    .resizable()
                    .interpolation(.none)
                    .frame(width: size.width * 0.44, height: size.height * 0.44)
            }
            .frame(width: size.width, height: size.height)
        case .modBar:
            HStack(spacing: 8) {
                Text("60 FPS")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(.white)
                Text("·")
                    .foregroundStyle(.white.opacity(0.5))
                Text("MODS")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Brand.orangeLight)
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .frame(width: size.width, height: size.height)
            .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.3), lineWidth: 1.5))
        default:
            Image(uiImage: tileImage(for: id))
                .resizable()
                .interpolation(.none)
                .frame(width: size.width, height: size.height)
        }
    }

    private func tileImage(for id: ControlID) -> UIImage {
        let icon: [String]
        switch id {
        case .jump: icon = PixelArt.jump
        case .sneak: icon = PixelArt.sneak
        case .use: icon = PixelArt.use
        case .inventory: icon = PixelArt.chest
        case .chat: icon = PixelArt.chat
        case .camera: icon = PixelArt.camera
        case .escape: icon = PixelArt.pause
        case .stick, .modBar: icon = []
        }
        return PixelArt.tile(16, pressed: false, lit: id == .use, icon: icon)
    }

    private var hotbarReference: some View {
        HStack(spacing: 2) {
            ForEach(0..<9, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.black.opacity(0.45))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(idx == 0 ? Color.white.opacity(0.85) : Color.white.opacity(0.35), lineWidth: idx == 0 ? 2 : 1)
                    )
                    .frame(width: 26, height: 26)
            }
        }
        .padding(4)
        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
    }
}
