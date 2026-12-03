import SwiftUI
import PhotosUI
import WebKit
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
            if !model.ready { SplashView().transition(.opacity).zIndex(10) }
        }
        .task { await model.warmUp() }
        .animation(.easeOut(duration: 0.45), value: model.ready)
        .sheet(isPresented: $model.youtubeOpen) {
            YouTubeSheet(model: model)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.panel)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(model.playing)
        .persistentSystemOverlays(model.playing ? .hidden : .automatic)
        .animation(.easeOut(duration: 0.25), value: model.playing)
        .sheet(isPresented: $model.sheetOpen) {
            SettingsSheet(model: model)
                .presentationDetents([.medium, .large])                          // half height while playing, so you can watch the change
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.visible)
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
    let symbol: String   // SF Symbol name
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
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
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct HudView: View {
    @ObservedObject var model: GameModel
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                GlassButton(symbol: "chevron.left", label: "Back to menu") { model.haptics.tick(); model.leave() }
                Text(model.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    .shadow(color: .black, radius: 3, y: 1).frame(maxWidth: .infinity, alignment: .leading)
                GlassButton(symbol: model.paused ? "play.fill" : "pause.fill", label: "Play or pause") { model.haptics.tick(); model.togglePause() }
                GlassButton(symbol: "arrow.counterclockwise", label: "Restart") { model.haptics.tick(); model.restart() }
                GlassButton(symbol: "gearshape.fill", label: "Settings") { model.haptics.tick(); model.sheetOpen = true }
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

private struct MenuButton: View {
    enum Kind { case primary, secondary }
    let title: String
    let symbol: String
    let kind: Kind
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity).frame(height: 54)
                .foregroundStyle(kind == .primary ? Color(white: 0.07) : Color.white)
                .background(kind == .primary ? Color.acc : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(kind == .primary ? Color.clear : Color.line, lineWidth: 1))
                .shadow(color: kind == .primary ? Color.acc.opacity(0.35) : .clear, radius: 14, y: 4)
        }
        .buttonStyle(PressScale())
    }
}

/// The app icon, shown large above the menu with a slow glow "breath".
private struct AppMark: View {
    let size: CGFloat
    var body: some View {
        TimelineView(.animation) { tl in
            let ph = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.0) / 3.0
            let b = 0.5 + 0.5 * sin(ph * 2 * .pi)
            Image("Logo").resizable().scaledToFit().frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
                .shadow(color: Color.acc.opacity(0.22 + 0.2 * b), radius: 18 + 14 * b)
                .shadow(color: Color(red: 0.16, green: 0.36, blue: 1).opacity(0.5), radius: 30, y: 8)
        }
        .accessibilityHidden(true)
    }
}

struct HomeView: View {
    @ObservedObject var model: GameModel
    @Binding var importing: Bool

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    VStack(spacing: 20) {
                        AppMark(size: 120)
                        VStack(spacing: 8) {
                            Text("Cavebeat").font(.system(size: 36, weight: .heavy, design: .rounded)).tracking(-0.4)
                            Text("Turn any song into a bouncing-cube light show.")
                                .font(.system(size: 16)).foregroundStyle(Color.dim).multilineTextAlignment(.center)
                        }
                    }
                    Spacer(minLength: 28)
                    VStack(spacing: 12) {
                        MenuButton(title: "Choose a Song", symbol: "music.note.list", kind: .primary) { model.haptics.tick(); importing = true }
                        MenuButton(title: "YouTube", symbol: "play.rectangle.fill", kind: .secondary) { model.haptics.tick(); model.youtubeOpen = true }
                        MenuButton(title: "Play Demo", symbol: "play.fill", kind: .secondary) { model.haptics.tick(); model.playDemo() }
                        MenuButton(title: "Settings", symbol: "slider.horizontal.3", kind: .secondary) { model.haptics.tick(); model.sheetOpen = true }
                    }
                    .frame(maxWidth: 340)
                    Spacer(minLength: 28)
                    Text("Only use music you have the right to play.")
                        .font(.system(size: 12.5)).foregroundStyle(Color.dim).multilineTextAlignment(.center)
                        .padding(.bottom, 8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            ZStack {
                Color.bg
                RadialGradient(colors: [Color(red: 27 / 255, green: 42 / 255, blue: 138 / 255).opacity(0.55), .clear], center: UnitPoint(x: 0.15, y: 0.0), startRadius: 0, endRadius: 560)
                RadialGradient(colors: [Color.acc.opacity(0.12), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 460)
            }.ignoresSafeArea()
        }
    }
}

// MARK: loading screen

struct SplashView: View {
    @State private var shown = false
    @State private var fill = 0.0
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            RadialGradient(colors: [Color(red: 27 / 255, green: 42 / 255, blue: 138 / 255).opacity(0.6), .clear], center: .center, startRadius: 0, endRadius: 420).ignoresSafeArea()
            VStack(spacing: 22) {
                Image("Logo").resizable().scaledToFit().frame(width: 140, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 140 * 0.2237, style: .continuous))
                    .shadow(color: Color.acc.opacity(0.45), radius: 30)
                    .scaleEffect(shown ? 1 : 0.82).opacity(shown ? 1 : 0)
                Text("Cavebeat").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white).opacity(shown ? 1 : 0)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(Color.acc).frame(width: 160 * fill)
                }.frame(width: 160, height: 4).opacity(shown ? 1 : 0)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6)) { shown = true }
            withAnimation(.easeInOut(duration: 1.6)) { fill = 1 }
        }
        .accessibilityLabel("Loading")
    }
}

// MARK: YouTube (experimental)

@MainActor
struct YouTubeSheet: View {
    @ObservedObject var model: GameModel
    @State private var query = ""
    @State private var results: [YTVideo] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var signedIn = false
    @State private var showSignIn = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: signedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle").foregroundStyle(signedIn ? Color.acc : .secondary)
                        Text(signedIn ? "Signed in to Google" : "Not signed in")
                        Spacer()
                        if signedIn { Button("Sign out") { Task { await YouTube.signOut(); signedIn = await YouTube.auth() != nil } }.buttonStyle(.bordered) }
                        else { Button("Sign in…") { showSignIn = true }.buttonStyle(.bordered) }
                    }
                    if !signedIn { Text("YouTube now asks most phones to prove they are not a bot. Signing in once in the window that opens lets the app download audio. Use a secondary Google account if you can: automated use may get an account flagged.").font(.footnote).foregroundStyle(.secondary) }
                }.listRowBackground(Color.white.opacity(0.07))
                if let errorText {
                    Section { Text(errorText).font(.footnote).foregroundStyle(.red) }.listRowBackground(Color.white.opacity(0.07))
                }
                if results.isEmpty && !loading && errorText == nil {
                    Section {
                        Text("Search for a song, or paste a YouTube link, then tap Search.")
                        Text("Experimental: this talks to YouTube directly from your phone, without any helper server. It can stop working whenever YouTube changes something, and it is against YouTube’s terms. Only use it for videos you have the right to play.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.listRowBackground(Color.white.opacity(0.07))
                }
                ForEach(results) { v in
                    Button { model.haptics.tick(); model.playYouTube(v) } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: v.thumbnail) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.08) }
                                .frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(v.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                                Text([v.channel, v.length].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.07))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.panel)
            .overlay { if loading { ProgressView().controlSize(.large) } }
            .navigationTitle("YouTube").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or paste a link")
            .onSubmit(of: .search) { go() }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { model.youtubeOpen = false }.fontWeight(.semibold) } }
        }
        .tint(.acc)
        .task { signedIn = await YouTube.auth() != nil }
        .sheet(isPresented: $showSignIn, onDismiss: { Task { signedIn = await YouTube.auth() != nil } }) { GoogleSignInView() }
    }

    private func go() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if let id = YouTube.videoID(from: q) { model.playYouTube(YTVideo(id: id, title: "", channel: "", length: "")); return }
        loading = true; errorText = nil
        Task {
            do { results = try await YouTube.search(q) }
            catch let e as YTError { results = []; errorText = e.text }
            catch { results = []; errorText = "Search failed: \(error.localizedDescription)" }
            loading = false
        }
    }
}

struct GoogleSignInView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SignInWebView().ignoresSafeArea(edges: .bottom)
                .navigationTitle("Sign in").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
        }
    }
}

private struct SignInWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())   // default (persistent) data store: the cookies survive
        // Google refuses sign-in in embedded views that do not look like Safari
        w.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1"
        w.load(URLRequest(url: URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fm.youtube.com%2F")!))
        return w
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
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

// MARK: Settings (a standard iOS grouped list, generated from `SettingsSchema`, the web `CFG`)

@MainActor
struct SettingsSheet: View {
    @ObservedObject var model: GameModel
    @State private var pickWall: PhotosPickerItem?
    @State private var pickCube: PhotosPickerItem?
    @State private var showWallPicker = false
    @State private var showCubePicker = false
    @State private var confirmReset = false

    private static let sections: [(title: String, rows: [SettingRow])] = {
        var out: [(title: String, rows: [SettingRow])] = []
        for r in SettingsSchema.rows {
            if case .section(let n) = r { out.append((n, [])) } else if !out.isEmpty { out[out.count - 1].rows.append(r) }
        }
        return out
    }()

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(Self.sections.enumerated()), id: \.offset) { _, sec in
                    Section(header: Text(sec.title)) {
                        ForEach(Array(sec.rows.enumerated()), id: \.offset) { _, row in rowView(row) }
                    }
                    .listRowBackground(Color.white.opacity(0.07))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.panel)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Reset", role: .destructive) { confirmReset = true } }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { model.sheetOpen = false }.fontWeight(.semibold) }
            }
            .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset Settings", role: .destructive) { model.haptics.tick(); model.resetSettings() }
            }
        }
        .tint(.acc)
        .photosPicker(isPresented: $showWallPicker, selection: $pickWall, matching: .images)
        .photosPicker(isPresented: $showCubePicker, selection: $pickCube, matching: .images)
        .onChange(of: pickWall) { _, item in load(item) { model.setCustomImage($0) }; pickWall = nil }
        .onChange(of: pickCube) { _, item in load(item) { model.setCubeImage($0) }; pickCube = nil }
    }

    private func load(_ item: PhotosPickerItem?, apply: @escaping @MainActor (UIImage) -> Void) {
        guard let item else { return }
        Task {
            if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { apply(img) }
        }
    }

    private func choose(_ key: String, _ v: SettingValue, rebuilds: Bool) {
        if case .string("custom") = v {   // "My image" needs an image first: open the picker instead of selecting nothing
            if key == "wallTex" && model.customImage == nil { showWallPicker = true; return }
            if key == "cubeTex" && model.cubeImage == nil { showCubePicker = true; return }
        }
        model.haptics.tick(); model.set(key, v, rebuilds: rebuilds)
    }

    @ViewBuilder private func rowView(_ row: SettingRow) -> some View {
        switch row {
        case .section:
            EmptyView()

        case .range(let key, let label, let lo, let hi, let step, let rebuilds, let format):
            let value = { () -> Double in if case .number(let v) = model.S[key] { return v } else { return lo } }()
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text(label); Spacer(); Text(format(value)).foregroundStyle(.secondary).monospacedDigit() }
                Slider(value: Binding(get: { value }, set: { v in
                    let snapped = (v / step).rounded() * step
                    if snapped != value { model.set(key, .number((snapped * 1e6).rounded() / 1e6), rebuilds: rebuilds) }
                }), in: lo...hi)
            }.padding(.vertical, 2)

        case .options(let key, let label, let opts, let rebuilds):
            let cur = opts.firstIndex { $0.1 == model.S[key] } ?? 0
            let sel = Binding<Int>(get: { cur }, set: { choose(key, opts[$0].1, rebuilds: rebuilds) })
            if opts.count <= 4 {
                VStack(alignment: .leading, spacing: 8) {
                    Text(label)
                    Picker(label, selection: sel) {
                        ForEach(0..<opts.count, id: \.self) { Text(opts[$0].0).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                }.padding(.vertical, 2)
            } else {
                Picker(label, selection: sel) {
                    ForEach(0..<opts.count, id: \.self) { Text(opts[$0].0).tag($0) }
                }.pickerStyle(.menu)
            }

        case .customImage(let key, let label):
            let isCube = key == "cubeTex"
            let img = isCube ? model.cubeImage : model.customImage
            VStack(alignment: .leading, spacing: 8) {
                Text(label)
                HStack(spacing: 10) {
                    Group {
                        if let img { Image(uiImage: img).resizable().scaledToFill() }
                        else { Image(systemName: "photo").foregroundStyle(.secondary) }
                    }
                    .frame(width: 44, height: 44).background(Color.white.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.line, lineWidth: 1))
                    Button(img == nil ? "Choose Image…" : "Change…") { if isCube { showCubePicker = true } else { showWallPicker = true } }
                        .buttonStyle(.bordered)
                    if img != nil {
                        Button("Remove", role: .destructive) { if isCube { model.setCubeImage(nil) } else { model.setCustomImage(nil) } }
                            .buttonStyle(.bordered)
                    }
                    Spacer(minLength: 0)
                }
            }.padding(.vertical, 2)
        }
    }
}
