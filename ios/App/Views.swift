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
        ZStack {
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.28, blue: 0.98), Color(red: 0.34, green: 0.12, blue: 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 88, height: 88)
                .shadow(color: Color.blue.opacity(0.65), radius: 25, y: 8)
                .shadow(color: Color.purple.opacity(0.35), radius: 38, y: 12)
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .stroke(.white.opacity(0.32), lineWidth: 1)
                .frame(width: 88, height: 88)
            Image(systemName: "cube.transparent")
                .font(.system(size: 48, weight: .medium))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.acc)
                .shadow(color: Color.acc.opacity(0.9), radius: 12)
                .rotation3DEffect(.degrees(-12), axis: (x: 1, y: 0, z: 0))
            Circle().fill(Color.acc).frame(width: 7, height: 7).blur(radius: 1)
                .offset(x: 29, y: -29)
                .shadow(color: Color.acc, radius: 8)
        }
        .accessibilityLabel("Shape Melody app icon")
    }
}

struct HomeView: View {
    @ObservedObject var model: GameModel
    @Binding var importing: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.bg
                RadialGradient(colors: [Color(red: 0.08, green: 0.22, blue: 0.88).opacity(0.48), .clear], center: UnitPoint(x: 0.15, y: 0.12), startRadius: 0, endRadius: 440)
                RadialGradient(colors: [Color.purple.opacity(0.24), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 420)
                Circle().fill(Color.blue.opacity(0.10)).frame(width: 280, height: 280).blur(radius: 90).offset(x: 125, y: -geo.size.height * 0.25)

                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 30)
                        Logo().padding(.bottom, 24)
                        Text("SHAPE MELODY")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .tracking(3.2)
                            .foregroundStyle(Color.acc)
                            .padding(.bottom, 9)
                        Text("See your music.\nFeel every beat.")
                            .font(.system(size: 35, weight: .bold, design: .rounded))
                            .tracking(-1.1)
                            .multilineTextAlignment(.center)
                            .lineSpacing(1)
                            .foregroundStyle(.white)
                            .shadow(color: Color.blue.opacity(0.28), radius: 18, y: 2)
                        Text("Turn any song into a glowing, bouncing-cube light show.")
                            .font(.system(size: 15))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color.dim)
                            .lineSpacing(4)
                            .frame(maxWidth: 310)
                            .padding(.top, 12)
                            .padding(.bottom, 32)

                        VStack(spacing: 12) {
                            Button { model.haptics.tick(); importing = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "music.note").font(.system(size: 18, weight: .bold))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Choose a song").font(.system(size: 16, weight: .bold))
                                        Text("Import audio from your device").font(.system(size: 12, weight: .medium)).opacity(0.78)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.doc.fill").font(.system(size: 17, weight: .semibold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 19)
                                .frame(maxWidth: .infinity, minHeight: 68)
                                .background(LinearGradient(colors: [Color(red: 0.16, green: 0.35, blue: 1), Color(red: 0.43, green: 0.20, blue: 0.94)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(.white.opacity(0.25), lineWidth: 1))
                                .shadow(color: Color.blue.opacity(0.42), radius: 22, y: 8)
                            }
                            .buttonStyle(PressScale())

                            Button { model.haptics.tick(); model.playDemo() } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.acc)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Try the demo").font(.system(size: 15, weight: .semibold))
                                        Text("Hear a sample melody").font(.system(size: 12)).foregroundStyle(Color.dim)
                                    }
                                    Spacer()
                                    Image(systemName: "waveform").foregroundStyle(Color.acc.opacity(0.9))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 19)
                                .frame(maxWidth: .infinity, minHeight: 62)
                                .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
                            }
                            .buttonStyle(PressScale())

                            Button { model.haptics.tick(); model.sheetOpen = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .semibold))
                                    Text("Customize experience").font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.dim)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 19)
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
                            }
                            .buttonStyle(PressScale())
                        }
                        .frame(maxWidth: 420)

                        Text("Only use music you have the right to play.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.dim.opacity(0.8))
                            .padding(.top, 22)
                        Spacer(minLength: 30)
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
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
