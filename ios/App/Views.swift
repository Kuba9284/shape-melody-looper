import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import SMLCore

private extension Color {
    static let acc = Color(red: 1, green: 0.898, blue: 0.231)                 // --acc  #ffe53b
    static let bg = Color(red: 5 / 255, green: 6 / 255, blue: 10 / 255)       // --bg   #05060a
    static let dim = Color(red: 139 / 255, green: 144 / 255, blue: 160 / 255) // --dim  #8b90a0
    static let glass = Color(red: 24 / 255, green: 26 / 255, blue: 36 / 255).opacity(0.74)
    static let line = Color.white.opacity(0.1)
    static let panel = Color(red: 16 / 255, green: 18 / 255, blue: 25 / 255) // #101219
}

struct ContentView: View {
    @StateObject private var model = GameModel()
    @State private var importing = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                let sq = model.S.frame == "sq"
                let side = min(geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing, geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
                CanvasView(model: model)
                    .frame(width: sq ? side : nil, height: sq ? side : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { if model.playing { model.toggleHud() } }
            }
            .ignoresSafeArea()

            if model.playing { HudView(model: model).transition(.opacity) }
            if !model.playing { HomeView(model: model, importing: $importing).transition(.opacity) }
            if let m = model.busyText { BusyView(text: m, progress: model.busyProgress) }
            ToastView(text: model.toastText)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(model.playing)
        .persistentSystemOverlays(model.playing ? .hidden : .automatic)
        .animation(.easeOut(duration: 0.25), value: model.playing)
        .sheet(isPresented: $model.sheetOpen) {
            SettingsSheet(model: model)
                .presentationDetents([.large])
                .presentationBackground(Color.panel)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio, .mp3, .wav], allowsMultipleSelection: false) { r in
            if case .success(let urls) = r, let u = urls.first { model.openFile(u) }
        }
        .onChange(of: model.sheetOpen) { _, open in if open { model.showHud() } }
    }
}

// MARK: HUD

private struct GlassButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(symbol).font(.system(size: 18)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .background(Color.glass, in: Circle())
                .overlay(Circle().stroke(Color.line, lineWidth: 1))
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
    }
}

private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.93 : 1).animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct HudView: View {
    @ObservedObject var model: GameModel
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                GlassButton(symbol: "‹", label: "Back to menu") { model.haptics.tick(); model.leave() }
                Text(model.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    .shadow(color: .black, radius: 3, y: 1).frame(maxWidth: .infinity, alignment: .leading)
                GlassButton(symbol: model.paused ? "▶" : "❚❚", label: "Play or pause") { model.haptics.tick(); model.togglePause() }
                GlassButton(symbol: "↺", label: "Restart") { model.haptics.tick(); model.restart() }
                GlassButton(symbol: "⚙", label: "Settings") { model.haptics.tick(); model.sheetOpen = true }
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 24)
            .background(LinearGradient(colors: [Color.black.opacity(0.8), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            Spacer()
        }
        .opacity(model.hudVisible ? 1 : 0)
        .offset(y: model.hudVisible ? 0 : -12)
        .allowsHitTesting(model.hudVisible)
        .animation(.easeOut(duration: 0.25), value: model.hudVisible)
    }
}

// MARK: Home

private struct Logo: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let p = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.2) / 3.2 * 4
            let corners: [CGPoint] = [CGPoint(x: -5, y: -4), CGPoint(x: 5, y: -4), CGPoint(x: 5, y: 5), CGPoint(x: -5, y: 5), CGPoint(x: -5, y: -4)]
            let i = Int(p), f = p - Double(i), e = f * f * (3 - 2 * f)   // ease-in-out between the four corners, like the CSS keyframes
            let a = corners[i], b = corners[i + 1]
            RoundedRectangle(cornerRadius: 9).fill(Color(red: 10 / 255, green: 63 / 255, blue: 224 / 255))
                .frame(width: 34, height: 34)
                .shadow(color: Color(red: 10 / 255, green: 63 / 255, blue: 224 / 255).opacity(0.6), radius: 11)
                .overlay(
                    Rectangle().stroke(Color.acc, lineWidth: 2.5).frame(width: 14, height: 14)
                        .shadow(color: .acc, radius: 5)
                        .offset(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e))
        }
    }
}

struct HomeView: View {
    @ObservedObject var model: GameModel
    @Binding var importing: Bool

    var body: some View {
        ZStack {
            Color.bg
            RadialGradient(colors: [Color(red: 27 / 255, green: 42 / 255, blue: 138 / 255).opacity(0.4), .clear], center: UnitPoint(x: 0.1, y: -0.1), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color.acc.opacity(0.094), .clear], center: .topTrailing, startRadius: 0, endRadius: 440)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        Logo()
                        Text("Shape Melody").font(.system(size: 24, weight: .heavy)).tracking(-0.5).frame(maxWidth: .infinity, alignment: .leading)
                        GlassButton(symbol: "⚙", label: "Settings") { model.haptics.tick(); model.sheetOpen = true }
                    }
                    Text("Turn any song into a bouncing-cube light show.").foregroundStyle(Color.dim).padding(.top, 6).padding(.horizontal, 2).padding(.bottom, 18)
                    HStack(spacing: 10) {
                        Button { model.haptics.tick(); importing = true } label: {
                            Text("Upload .mp3 / .wav").fontWeight(.bold).frame(maxWidth: .infinity).frame(height: 54)
                                .background(LinearGradient(colors: [Color(red: 0x2a / 255, green: 0x5b / 255, blue: 1), Color(red: 0x7a / 255, green: 0x3c / 255, blue: 1)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                        }.buttonStyle(PressScale())
                        Button { model.haptics.tick(); model.playDemo() } label: {
                            Text("Play demo").fontWeight(.bold).frame(maxWidth: .infinity).frame(height: 54)
                                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.line, lineWidth: 1))
                        }.buttonStyle(PressScale())
                    }.padding(.top, 14).padding(.bottom, 6)
                    Text("Only use music you have the right to play.").font(.system(size: 12.5)).foregroundStyle(Color.dim).padding(.horizontal, 2).padding(.top, 10)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: 640)
                .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 30)
                .frame(maxWidth: .infinity)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: overlays

struct BusyView: View {
    let text: String
    let progress: Double?
    @State private var spin = false
    var body: some View {
        VStack(spacing: 14) {
            Circle().trim(from: 0, to: 0.25).stroke(Color.acc, style: StrokeStyle(lineWidth: 3, lineCap: .butt))
                .background(Circle().stroke(Color.white.opacity(0.15), lineWidth: 3))
                .frame(width: 38, height: 38).rotationEffect(.degrees(spin ? 360 : 0))
                .animation(.linear(duration: 0.8).repeatForever(autoreverses: false), value: spin)
            Text(text).foregroundStyle(.white)
            if let progress {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(Color.acc).frame(width: 260 * min(1, max(0, progress / 100)))
                }.frame(width: 260, height: 5).animation(.linear(duration: 0.15), value: progress)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.82).ignoresSafeArea())
        .background(.ultraThinMaterial)
        .onAppear { spin = true }
    }
}

struct ToastView: View {
    let text: String?
    var body: some View {
        VStack {
            Spacer()
            Text(text ?? "").multilineTextAlignment(.center).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color(red: 29 / 255, green: 32 / 255, blue: 48 / 255), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line, lineWidth: 1))
                .frame(maxWidth: 440)
                .padding(.bottom, 24).padding(.horizontal, 16)
                .opacity(text == nil ? 0 : 1).offset(y: text == nil ? 20 : 0)
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.25), value: text)
    }
}

// MARK: Settings (rendered from the same declarative schema as the web `CFG`)

struct SettingsSheet: View {
    @ObservedObject var model: GameModel
    @State private var pick: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.system(size: 18, weight: .bold))
                Spacer()
                GlassButton(symbol: "✕", label: "Close") { model.sheetOpen = false }
            }.padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(SettingsSchema.rows.enumerated()), id: \.offset) { _, row in rowView(row) }
                }.padding(.horizontal, 20).padding(.bottom, 14)
            }
            HStack(spacing: 10) {
                Button { model.haptics.tick(); model.resetSettings() } label: {
                    Text("Reset").fontWeight(.bold).frame(maxWidth: .infinity).frame(height: 48)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
                }
                Button { model.haptics.tick(); model.sheetOpen = false } label: {
                    Text("Done").fontWeight(.bold).frame(maxWidth: .infinity).frame(height: 48)
                        .background(Color.acc, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(Color(white: 0.07))
                }
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 14)
        }
        .foregroundStyle(.white)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { model.setCustomImage(img) }
                pick = nil
            }
        }
    }

    @ViewBuilder private func rowView(_ row: SettingRow) -> some View {
        switch row {
        case .section(let name):
            Text(name.uppercased()).font(.system(size: 12, weight: .semibold)).tracking(1).foregroundStyle(Color.acc).padding(.top, 18).padding(.bottom, 4)

        case .range(let key, let label, let lo, let hi, let step, let rebuilds, let format):
            let value = { () -> Double in if case .number(let v) = model.S[key] { return v } else { return lo } }()
            VStack(spacing: 2) {
                HStack { Text(label).fontWeight(.medium); Spacer(); Text(format(value)).foregroundStyle(Color.dim).monospacedDigit() }
                Slider(value: Binding(get: { value }, set: { v in
                    let snapped = (v / step).rounded() * step
                    if snapped != value { model.set(key, .number((snapped * 1e6).rounded() / 1e6), rebuilds: rebuilds) }
                }), in: lo...hi).tint(.acc).frame(height: 30)
            }.padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }

        case .options(let key, let label, let opts, let rebuilds):
            VStack(alignment: .leading, spacing: 6) {
                Text(label).fontWeight(.medium)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 4)], spacing: 4) {
                    ForEach(Array(opts.enumerated()), id: \.offset) { _, o in
                        let on = model.S[key] == o.1
                        Button {
                            if case .string("custom") = o.1, model.customImage == nil { return }   // needs an image first, like the web
                            model.haptics.tick(); model.set(key, o.1, rebuilds: rebuilds)
                        } label: {
                            Text(o.0).font(.system(size: 13.5, weight: on ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(on ? Color.acc : .clear, in: RoundedRectangle(cornerRadius: 9))
                                .foregroundStyle(on ? Color(white: 0.07) : Color.dim)
                        }
                    }
                }.padding(3).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }.padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }

        case .customImage(let label):
            VStack(alignment: .leading, spacing: 6) {
                Text(label).fontWeight(.medium)
                HStack(spacing: 8) {
                    if let img = model.customImage {
                        Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.line, lineWidth: 1))
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Text("Choose image…").frame(height: 38).padding(.horizontal, 14)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line, lineWidth: 1))
                    }
                    Button { model.setCustomImage(nil) } label: {
                        Text("Remove").frame(height: 38).padding(.horizontal, 14)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line, lineWidth: 1))
                    }
                }
            }.padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
        }
    }
}
