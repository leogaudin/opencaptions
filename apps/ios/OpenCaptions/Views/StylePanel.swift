import OpenCaptionsKit
import SwiftUI

/// The presets and every style control the web editor has, plus the timing offset.
struct StylePanel: View {
    let model: EditorModel
    let presets: [Preset]

    @State private var choosingFont = false
    @State private var tab = Tab.presets
    @State private var showPro = false
    /// The name a new preset of the user's is being given, while they are asked for one.
    @State private var naming: String?
    @State private var presetError: String?
    /// The link of each of the user's presets, to share it with.
    @State private var links: [String: URL] = [:]
    /// The background, animation and blend choices, each drawn in the caption's current look.
    @State private var backgroundTiles: [Background: CGImage] = [:]
    @State private var animationTiles: [CaptionAnimation: CGImage] = [:]
    @State private var blendTiles: [CaptionBlend: CGImage] = [:]
    @Environment(AppModel.self) private var app

    /// The style sheet's pages, so that no one page is long and the video stays in view.
    private enum Tab: String, CaseIterable, Identifiable {
        case presets, text, background, animation, outline, blend, timing
        var id: Self { self }
        var title: LocalizedStringKey {
            switch self {
            case .presets: "Presets"
            case .text: "Text"
            case .background: "Background"
            case .animation: "Animation"
            case .outline: "Outline"
            case .blend: "Blend"
            case .timing: "Timing"
            }
        }
        var icon: String {
            switch self {
            case .presets: "sparkles"
            case .text: "textformat"
            case .background: "rectangle.inset.filled"
            case .animation: "wand.and.stars"
            case .outline: "pencil.and.outline"
            case .blend: "circle.lefthalf.filled"
            case .timing: "clock"
            }
        }
    }
    private var style: StyleConfig { model.project.styleConfig }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            ScrollView {
                VStack(spacing: 24) { content }
                    .padding(16)
            }
        }
        .background(Theme.background)
        .tint(Theme.accent)
        .task(id: TileKey(tab: tab, look: tileLook)) { await drawTiles() }
        #if DEBUG
            .task {
                let env = ProcessInfo.processInfo.environment
                if env["OC_SHOW_FONTS"] != nil { choosingFont = true }
                if let name = env["OC_STYLE_TAB"], let shown = Tab.allCases.first(where: { "\($0)" == name.lowercased() }) { tab = shown }
            }
        #endif
        .sheet(isPresented: $showPro) { ProSheet() }
        .alert("Save as a preset", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name, e.g. My podcast", text: Binding(get: { naming ?? "" }, set: { naming = $0 }))
            Button("Cancel", role: .cancel) {}
            Button("Save") { saveCurrentStyle() }
        }
        .alert(
            "Could not save the preset.", isPresented: Binding(get: { presetError != nil }, set: { if !$0 { presetError = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(presetError ?? "")
        }
        .sheet(isPresented: $choosingFont) {
            FontPickerSheet(current: style.font, suggested: fonts) { family in
                model.updateStyle { $0.font = family }
            }
            .presentationDetents([.large])
            .presentationBackground(Theme.background)
            .presentationCornerRadius(24)
        }
    }


    /// The user's own presets, above the built-in ones: the current style saved under a name, kept on
    /// this device, and deleted from a tile's menu.
    private var savedPresets: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Side by side where both fit on a line; in a longer language, the button goes under the title.
            ViewThatFits(in: .horizontal) {
                HStack {
                    presetsTitle
                    Spacer()
                    saveButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    presetsTitle
                    saveButton
                }
            }
            .padding(.horizontal, 4)
            if app.savedPresets.presets.isEmpty {
                Text("Style a caption the way you like, then save it here to use on any video.")
                    .scaledFont(12).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)
            } else {
                PresetStrip(
                    presets: app.savedPresets.presets, active: { style.matches($0) },
                    apply: { preset in
                        if app.entitlements.locks(saved: preset, among: app.presets) {
                            showPro = true
                        } else {
                            model.apply(preset)
                        }
                    },
                    delete: { try? app.savedPresets.delete(id: $0.id) }, links: links
                )
                .card()
                Text(ThisDevice.presetMenuHint)
                    .scaledFont(12).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)
            }
        }
        .task(id: app.savedPresets.presets.map(\.id)) { await makeLinks() }
    }

    private var presetsTitle: some View {
        Text("Your presets").scaledFont(13, weight: .semibold).foregroundStyle(Theme.textSecondary).lineLimit(1)
    }

    private var saveButton: some View {
        Button("Save as a preset", systemImage: "bookmark") { naming = "" }
            .buttonStyle(PillButtonStyle())
    }

    private func makeLinks() async {
        for preset in app.savedPresets.presets where links[preset.id] == nil {
            links[preset.id] = try? await CaptionEngine.shared.link(for: .init(name: preset.name, config: preset.config))
        }
    }

    private func saveCurrentStyle() {
        let name = naming ?? ""
        naming = nil
        do {
            try app.savedPresets.save(name: name, config: style)
        } catch {
            presetError = SavedPresets.explain(error)
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .presets:
            savedPresets
            section {
                PresetStrip(presets: presets, active: { style.matches($0) }, apply: { preset in
                    if app.entitlements.locks(preset: preset) { showPro = true } else { model.apply(preset) }
                })
            }
        case .text:
            section {
                Row("Font") {
                    Button { choosingFont = true } label: {
                        HStack(spacing: 6) {
                            FontName(family: style.font, size: 16)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(Theme.textPrimary)
                        .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                LabeledSlider("Size", value: intBinding(\.fontSize), range: CaptionGestures.fontSizeRange, step: 1)
                InlinePicker(
                    title: "Letter case", options: TextCase.allCases, selection: model.binding(\.textCase),
                    label: { $0 == .upper ? "Uppercase" : "Normal" })
                InlinePicker(
                    title: "Slant", options: [false, true], selection: model.binding(\.italic),
                    label: { $0 ? "Italic" : "Upright" })
                InlinePicker(
                    title: "Alignment", options: [CaptionAlign.left, .center, .right, .justify],
                    selection: Binding(get: { style.align }, set: { model.setAlign($0) }), label: alignName)
                LabeledSlider("Letter spacing", value: model.binding(\.letterSpacing), range: -0.2...1, step: 0.01)
                LabeledSlider("Stretch", value: model.binding(\.stretch), range: 0.5...2, step: 0.01)
                Row("Text color") { ColorPicker("Text color", selection: color(\.textColor), supportsOpacity: false).labelsHidden() }
                InlinePicker(
                    title: "Fill", options: [false, true], selection: gradientOn, label: { $0 ? "Gradient" : "Solid" })
                if !style.fillColors.isEmpty {
                    Row("Gradient colors") {
                        colorList(\.fillColors, label: "Gradient colors", add: "Add a gradient color", remove: "Remove this gradient color")
                    }
                }
                Row("Highlight colors") { highlightColors }
                LabeledSlider("Words per line", value: intBinding(\.wordsPerLine), range: 1...10, step: 1)
                LabeledSlider("Word spacing", value: model.binding(\.wordSpacing), range: 0...0.6, step: 0.02)
                LabeledSlider("Float", value: model.binding(\.floating), range: 0...1, step: 0.05)
            }
        case .background:
            section {
                ChoiceStrip(
                    options: Background.allCases, selection: style.background, title: backgroundName,
                    images: backgroundTiles, pick: { choice in model.updateStyle { $0 = $0.withBackground(choice) } })
                if style.background != .none {
                    Row("Color") { ColorPicker("Background color", selection: color(\.backgroundColor), supportsOpacity: false).labelsHidden() }
                    LabeledSlider("Opacity", value: model.binding(\.backgroundOpacity), range: 0...1, step: 0.05)
                }
            }
        case .animation:
            section {
                ChoiceStrip(
                    options: CaptionAnimation.allCases, selection: style.animation, title: animationName,
                    images: animationTiles, pick: { choice in model.updateStyle { $0.animation = choice } })
            }
        case .outline:
            section {
                LabeledSlider("Outline", value: model.binding(\.strokeWidth), range: 0...10, step: 0.5)
                if style.strokeWidth > 0 {
                    Row("Outline color") { ColorPicker("Outline color", selection: color(\.strokeColor), supportsOpacity: false).labelsHidden() }
                }
                LabeledSlider("Shadow", value: model.binding(\.shadowBlur), range: 0...20, step: 1)
                LabeledSlider("Shadow right", value: model.binding(\.shadowOffsetX), range: -40...40, step: 1)
                LabeledSlider("Shadow down", value: model.binding(\.shadowOffsetY), range: -40...40, step: 1)
                if style.shadowBlur > 0 || style.shadowOffsetX != 0 || style.shadowOffsetY != 0 {
                    Row("Shadow color") { ColorPicker("Shadow color", selection: color(\.shadowColor, alpha: true), supportsOpacity: true).labelsHidden() }
                }
                if style.shadowBlur <= 0 && (style.shadowOffsetX != 0 || style.shadowOffsetY != 0) {
                    LabeledSlider("Extrusion shading", value: model.binding(\.extrudeShade), range: 0...1, step: 0.05)
                    InlinePicker(
                        title: "Extrusion", options: [false, true], selection: extrusionGraded,
                        label: { $0 ? "Gradient" : "Solid" })
                    if extrusionGraded.wrappedValue {
                        Row("Extrusion back color") { ColorPicker("Extrusion back color", selection: color(\.extrudeBack), supportsOpacity: false).labelsHidden() }
                    }
                }
                LabeledSlider("Glow", value: model.binding(\.glowBlur), range: 0...40, step: 1)
                if style.glowBlur > 0 {
                    Row("Glow color") { ColorPicker("Glow color", selection: color(\.glowColor), supportsOpacity: false).labelsHidden() }
                }
            }
        case .blend:
            section(footer: "Each tile shows the mode on sample colors, over light and dark. Your captions' colors mix with the video's, and a video saved with a blend is SDR.") {
                ChoiceStrip(
                    options: CaptionBlend.allCases, selection: style.blend, title: blendName, images: blendTiles,
                    locked: { app.entitlements.locks(blend: $0) },
                    pick: { choice in
                        if app.entitlements.locks(blend: choice) { showPro = true } else { model.updateStyle { $0.blend = choice } }
                    })
            }
        case .timing:
            section(footer: "Moves every caption against the audio, without transcribing again.") {
                OffsetControl(model: model)
            }
        }
    }

    /// Icons with names, as a row that scrolls if the width is short: the chosen one on a raised pill.
    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Tab.allCases) { item in
                    let chosen = item == tab
                    Button { tab = item } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.icon).font(.system(size: 17, weight: .semibold))
                            Text(item.title).scaledFont(11, weight: .semibold)
                        }
                        .foregroundStyle(chosen ? Theme.textPrimary : Theme.textSecondary)
                        .frame(minWidth: 62).padding(.vertical, 7).padding(.horizontal, 6)
                        .background(chosen ? Theme.raised : .clear, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
    }

    /// What the tiles in view depend on: the look without the choice they offer (picking one must not
    /// redraw them) and without where and how big the caption is, which the tiles ignore.
    private var tileLook: StyleConfig {
        var look = style
        look.positionX = 0
        look.positionY = 0
        look.fontSize = 0
        if tab == .background { look.background = .none }
        if tab == .animation { look.animation = .wordHighlight }
        if tab == .blend { look.blend = .normal }
        return look
    }

    private struct TileKey: Equatable {
        let tab: Tab
        let look: StyleConfig
    }

    /// Draws the choices of the tab in view, in the look the caption has now.
    private func drawTiles() async {
        let base = style
        switch tab {
        case .background:
            let looks = Background.allCases.map { ("bg-\($0.rawValue)", base.withBackground($0)) }
            let drawn = await PresetPreviews.draw(looks, fonts: app.fontCache)
            backgroundTiles = Dictionary(uniqueKeysWithValues: Background.allCases.compactMap { c in
                drawn["bg-\(c.rawValue)"].map { (c, $0) } })
        case .animation:
            let looks = CaptionAnimation.allCases.map { choice -> (String, StyleConfig) in
                var look = base
                look.animation = choice
                return ("an-\(choice.rawValue)", look)
            }
            let drawn = await PresetPreviews.draw(looks, fonts: app.fontCache)
            animationTiles = Dictionary(uniqueKeysWithValues: CaptionAnimation.allCases.compactMap { c in
                drawn["an-\(c.rawValue)"].map { (c, $0) } })
        case .blend:
            let looks = CaptionBlend.allCases.map { choice -> (String, StyleConfig) in
                var look = base
                look.blend = choice
                return ("bl-\(choice.rawValue)", look)
            }
            let drawn = await PresetPreviews.draw(looks, sample: true, fonts: app.fontCache)
            blendTiles = Dictionary(uniqueKeysWithValues: CaptionBlend.allCases.compactMap { c in
                drawn["bl-\(c.rawValue)"].map { (c, $0) } })
        default: break
        }
    }

    // MARK: Layout

    private func section<Content: View>(
        footer: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        // The tab names the section, so there is no title over it.
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 16, content: content).card()
            if let footer {
                Text(footer).scaledFont(12).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)
            }
        }
    }

    /// The families the app can draw: the bundled face, the presets', and the current one.
    private var fonts: [String] {
        var seen = Set<String>()
        return (["Inter"] + presets.map(\.config.font) + [style.font]).filter { seen.insert($0).inserted }
    }

    /// Named as Photoshop names its layer blend modes.
    private func blendName(_ blend: CaptionBlend) -> LocalizedStringKey {
        switch blend {
        case .normal: "Normal"
        case .darken: "Darken"
        case .multiply: "Multiply"
        case .lighten: "Lighten"
        case .screen: "Screen"
        case .colorDodge: "Color Dodge"
        case .overlay: "Overlay"
        case .hardLight: "Hard Light"
        case .difference: "Difference"
        case .exclusion: "Exclusion"
        }
    }

    private func backgroundName(_ background: Background) -> LocalizedStringKey {
        switch background {
        case .none: "None"
        case .solid: "Solid"
        case .pill: "Pill"
        case .square: "Square"
        }
    }

    private func alignName(_ align: CaptionAlign) -> LocalizedStringKey {
        switch align {
        case .left: "Left"
        case .center: "Center"
        case .right: "Right"
        case .justify: "Justify"
        }
    }

    private func animationName(_ animation: CaptionAnimation) -> LocalizedStringKey {
        switch animation {
        case .wordHighlight: "Highlight"
        case .highlightBox: "Box"
        case .wordPop: "Pop"
        case .wordFade: "Fade"
        case .wordSweep: "Karaoke"
        case .wordUnderline: "Underline"
        case .typewriter: "Typewriter"
        case .none: "None"
        case .wordBounce: "Bounce"
        case .lyricFocus: "Focus"
        case .highlightSlide: "Slide"
        case .lineBar: "Progress"
        case .stickers: "Stickers"
        case .wordPress: "Press"
        case .letterRise: "Rise"
        case .wordSlam: "Slam"
        case .drift: "Drift"
        case .blurIn: "Blur In"
        case .glint: "Glint"
        case .weight: "Weight"
        case .saber: "Saber"
        case .signal: "Signal"
        case .trailer: "Trailer"
        case .marker: "Marker"
        case .decode: "Decode"
        case .rays: "Rays"
        case .echo: "Echo"
        case .reveal: "Reveal"
        case .depth: "Depth"
        case .liquid: "Liquid"
        case .elastic: "Elastic"
        case .split: "Split"
        case .block: "Block"
        case .beat: "Beat"
        case .flap: "Flap"
        case .count: "Count"
        case .scroll: "Scroll"
        case .reel: "Reel"
        case .fill: "Fill"
        case .snap: "Snap"
        case .pulse: "Pulse"
        case .knockout: "Knockout"
        case .mirror: "Mirror"
        case .fold: "Fold"
        case .embers: "Embers"
        case .shatter: "Shatter"
        case .spray: "Spray"
        case .resolve: "Resolve"
        case .morph: "Morph"
        case .ripple: "Ripple"
        }
    }

    private func intBinding(_ keyPath: WritableKeyPath<StyleConfig, Int>) -> Binding<Double> {
        Binding(
            get: { Double(model.project.styleConfig[keyPath: keyPath]) },
            set: { value in model.updateStyle { $0[keyPath: keyPath] = Int(value.rounded()) } })
    }

    /// How many highlight colours a style holds, the API's limit.
    private static let maxHighlightColors = 4
    /// Where a new highlight colour starts: the next of these, so it differs from the one before.
    private static let addedColors = ["#FFE600", "#22D3EE", "#FF4D8D", "#22E06B"]

    /// The highlight colours, the first being the primary: a picker for each, a way to drop all but the
    /// first, and one to add another.
    private var highlightColors: some View {
        colorList(\.highlightColors, label: "Highlight colors", add: "Add a highlight color", remove: "Remove this highlight color")
    }

    /// A row of pickers over a list of colours, a plus to add one and a cross on all but the first to remove it.
    private func colorList(
        _ keyPath: WritableKeyPath<StyleConfig, [String]>, label: LocalizedStringKey, add: LocalizedStringKey,
        remove: LocalizedStringKey
    ) -> some View {
        let colors = style[keyPath: keyPath]
        return HStack(spacing: 10) {
            ForEach(Array(colors.enumerated()), id: \.offset) { index, _ in
                HStack(spacing: 2) {
                    ColorPicker(label, selection: listColor(keyPath, at: index), supportsOpacity: false)
                        .labelsHidden()
                    if index > 0 {
                        Button {
                            model.updateStyle {
                                $0[keyPath: keyPath].remove(at: index)
                                // A gradient needs two colours: fewer is a plain fill.
                                if keyPath == \.fillColors, $0.fillColors.count < 2 { $0.fillColors = [] }
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                        }
                        .accessibilityLabel(remove)
                    }
                }
            }
            if colors.count < Self.maxHighlightColors {
                Button {
                    model.updateStyle { $0[keyPath: keyPath].append(Self.addedColors[$0[keyPath: keyPath].count % Self.addedColors.count]) }
                } label: {
                    Image(systemName: "plus.circle").foregroundStyle(Theme.textPrimary)
                }
                .accessibilityLabel(add)
            }
        }
    }

    private func listColor(_ keyPath: WritableKeyPath<StyleConfig, [String]>, at index: Int) -> Binding<Color> {
        Binding(
            get: {
                let colors = model.project.styleConfig[keyPath: keyPath]
                return ColorHex.color(colors.indices.contains(index) ? colors[index] : "#FFFFFF")
            },
            set: { value in
                model.updateStyle {
                    if $0[keyPath: keyPath].indices.contains(index) {
                        $0[keyPath: keyPath][index] = ColorHex.hex(value, withAlpha: false)
                    }
                }
            })
    }

    /// Plain colour or a gradient over each word's letters: turning it on starts from the text colour.
    /// An extrusion fades to a back colour when it has one; "none" is a fully transparent colour.
    private var extrusionGraded: Binding<Bool> {
        Binding(
            get: { model.project.styleConfig.extrudeBack != "#00000000" },
            set: { on in model.updateStyle { $0.extrudeBack = on ? Self.addedColors[0] : "#00000000" } })
    }

    private var gradientOn: Binding<Bool> {
        Binding(
            get: { !model.project.styleConfig.fillColors.isEmpty },
            set: { on in
                model.updateStyle { $0.fillColors = on ? [$0.textColor, Self.addedColors[0]] : [] }
            })
    }

    private func color(_ keyPath: WritableKeyPath<StyleConfig, String>, alpha: Bool = false) -> Binding<Color> {
        Binding(
            get: { ColorHex.color(model.project.styleConfig[keyPath: keyPath]) },
            set: { value in model.updateStyle { $0[keyPath: keyPath] = ColorHex.hex(value, withAlpha: alpha) } })
    }
}

// MARK: Components

/// A label at the left and a control at the right.
private struct Row<Control: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let control: Control

    init(_ title: LocalizedStringKey, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    var body: some View {
        HStack {
            Text(title).scaledFont(15, weight: .medium)
            Spacer()
            control
        }
    }
}

/// A slider with its name and value above it.
private struct LabeledSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    init(_ title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, step: Double) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title).scaledFont(15, weight: .medium)
                Spacer()
                Text(value.formatted(.number.precision(.fractionLength(0...2))))
                    .scaledFont(14, weight: .semibold).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            SteppedSlider(value: $value, range: range, step: step)
        }
    }
}

/// Nudge every caption earlier or later: a slider for the coarse move, buttons for 50 ms.
private struct OffsetControl: View {
    let model: EditorModel

    var body: some View {
        let ms = model.project.captionOffsetMs
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text(ms == 0 ? "0 ms" : "\(ms > 0 ? "+" : "")\(ms) ms")
                    .scaledFont(20, weight: .heavy).monospacedDigit()
                Spacer()
                nudge("minus", "Earlier by 50 milliseconds") { model.setOffset(ms: ms - 50) }
                nudge("plus", "Later by 50 milliseconds") { model.setOffset(ms: ms + 50) }
                nudge("arrow.counterclockwise", "Reset the offset") { model.setOffset(ms: 0) }
                    .disabled(ms == 0)
            }
            SteppedSlider(
                value: Binding(get: { Double(ms) }, set: { model.setOffset(ms: Int($0.rounded())) }),
                range: Double(EditorModel.offsetRangeMs.lowerBound)...Double(EditorModel.offsetRangeMs.upperBound),
                step: 10)
        }
    }

    private func nudge(_ symbol: String, _ label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold))
                .frame(width: 34, height: 34)
                .background(Theme.raised, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
