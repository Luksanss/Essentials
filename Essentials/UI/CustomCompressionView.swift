import SwiftUI

/// What a drop on Custom… opens, in the zone's place (spec sheet § Custom compression), including
/// its chrome and shadow room: a header, the settings for what was dropped (Video, Photos or
/// both), about how big the result will be, and Cancel and Compress. Nothing compresses until
/// Compress, which Return presses too.
///
/// The controls read and write `actions.customSettings`; the estimate comes back in `content`.
struct CustomCompressionView: View {
    let content: CustomContent
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens
    /// Counts the changes made here, so the controls redraw after one even if `actions` isn't
    /// observable (the gallery's stand-in isn't).
    @State private var changes = 0

    init(content: CustomContent, actions: any SurfaceActions) {
        self.content = content
        self.actions = actions
    }

    var body: some View {
        let _ = changes
        VStack(alignment: .leading, spacing: 0) {
            header
            SurfaceSeparator(top: 0)
            if content.showsVideo {
                SectionTitle("Video")
                videoRows
            }
            if content.showsPhotos {
                SectionTitle("Photos")
                photoRows
            }
            SurfaceSeparator()
            estimate
            if content.canSend {
                CustomRow("Then send with quickUschovna") {
                    SwitchButton(label: "Then send with quickUschovna", isOn: actions.customSettings.thenSend) {
                        update { $0.thenSend.toggle() }
                    }
                }
            }
            SurfaceSeparator()
            if case .naming(let error) = content.keeping {
                PresetNaming(error: error, actions: actions)
            } else {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    SurfaceButton(title: "Cancel", isProminent: false, action: actions.cancelCustomCompression)
                    SurfaceButton(title: content.actionLabel, action: actions.startCustomCompression)
                        .keyboardShortcut(.defaultAction)
                }
                .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
            }
        }
        .foregroundStyle(tokens.fg)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Custom compression")
        .surfaceChrome(padding: EdgeInsets(all: 6), entrance: .slideIn)
    }

    private var header: some View {
        HStack(spacing: 10) {
            SurfaceDisc(color: tokens.fill) {
                GlyphLine(.custom, size: 16)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Custom compression")
                        .surfaceFont(13, .semibold)
                        .fixedSize()
                    Spacer(minLength: 0)
                    keeping
                }
                SplitNameText(name: content.name, suffix: content.size)
                    .surfaceFont(12)
                    .foregroundStyle(tokens.fg2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 8, trailing: 10))
    }

    /// At the title's right: "Keep as Preset", or that these settings were just kept. Not in the
    /// design.
    @ViewBuilder private var keeping: some View {
        switch content.keeping {
        case .offered:
            SurfaceLinkButton(title: "Keep as Preset", action: actions.startNamingPreset)
                .help("Gives these settings a name and a place in the drop zone")
        case .full:
            Text("Keep as Preset")
                .surfaceFont(11, .semibold)
                .foregroundStyle(tokens.fg3)
                .fixedSize()
                .help("The drop zone has room for \(PresetRules.most) presets. Delete one in the panel first.")
        case .kept(let name):
            Text("✓ Kept")
                .surfaceFont(11, .semibold)
                .foregroundStyle(tokens.accent)
                .fixedSize()
                .help("“\(name)” is in the drop zone now")
                .accessibilityLabel("Kept as \(name)")
        case .naming:
            EmptyView()
        }
    }

    // MARK: Settings

    @ViewBuilder private var videoRows: some View {
        CustomRow("Size limit") {
            PopUpButton(title: "Size limit", options: VideoSettings.SizeLimit.choices, label: \.label,
                        selection: video(\.sizeLimit))
        }
        CustomRow("Resolution") {
            PopUpButton(title: "Resolution", options: VideoSettings.Resolution.choices, label: \.label,
                        selection: video(\.resolution))
        }
        CustomRow("Quality") {
            QualitySlider(steps: video(\.quality))
        }
        CustomRow("Codec") {
            SegmentedControl(title: "Codec", options: VideoSettings.Codec.allCases, label: \.label,
                             selection: video(\.codec))
        }
        CustomRow("Frame rate") {
            PopUpButton(title: "Frame rate", options: VideoSettings.FrameRate.choices, label: \.label,
                        selection: video(\.frameRate))
        }
        CustomRow("Audio") {
            PopUpButton(title: "Audio", options: VideoSettings.Audio.allCases, label: \.label,
                        selection: video(\.audio))
        }
    }

    @ViewBuilder private var photoRows: some View {
        CustomRow("Longest side") {
            PopUpButton(title: "Longest side", options: PhotoSettings.LongestSide.choices, label: \.label,
                        selection: photo(\.longestSide))
        }
        CustomRow("Format") {
            SegmentedControl(title: "Format", options: PhotoSettings.Format.allCases, label: \.label,
                             selection: photo(\.format))
        }
        CustomRow("Quality") {
            // PNG has no quality to choose, so the slider dims and stays where it was.
            QualitySlider(steps: photo(\.quality), isDimmed: actions.customSettings.compress.photo.format == .png)
        }
        CustomRow("Keep location") {
            SwitchButton(label: "Keep location", isOn: actions.customSettings.compress.photo.keepLocation) {
                update { $0.compress.photo.keepLocation.toggle() }
            }
        }
    }

    // MARK: The estimate

    /// "About 431.5 MB · from 2.4 GB" and the saving, a bar showing the result's share of the
    /// original, and where the result goes.
    private var estimate: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(content.estimate)
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize()
                Text(content.from)
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.fg2)
                Spacer(minLength: 4)
                Text(content.saving)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .fixedSize()
                    .foregroundStyle(tokens.fg2)
            }
            .lineLimit(1)
            .frame(height: SurfaceLine.height(13))
            SurfaceBar(fraction: content.fraction, color: tokens.accent)
                .surfaceAnimation(.surfaceEntrance, value: content.fraction)
                .accessibilityElement()
                .accessibilityLabel("The result is about \(Int((content.fraction * 100).rounded())) % of the original’s size")
            Text(content.destination)
                .surfaceFont(11)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(tokens.fg2)
        }
        .padding(EdgeInsets(top: 4, leading: 10, bottom: 6, trailing: 10))
    }

    // MARK: Reading and writing the settings

    private func update(_ change: (inout CustomSettings) -> Void) {
        var settings = actions.customSettings
        change(&settings)
        actions.customSettings = settings
        changes &+= 1
    }

    private func video<Value>(_ keyPath: WritableKeyPath<VideoSettings, Value>) -> Binding<Value> {
        Binding(get: { actions.customSettings.compress.video[keyPath: keyPath] },
                set: { value in update { $0.compress.video[keyPath: keyPath] = value } })
    }

    private func photo<Value>(_ keyPath: WritableKeyPath<PhotoSettings, Value>) -> Binding<Value> {
        Binding(get: { actions.customSettings.compress.photo[keyPath: keyPath] },
                set: { value in update { $0.compress.photo[keyPath: keyPath] = value } })
    }
}

/// The bottom row while a preset is being named: the field, Cancel and Keep. Return keeps, and
/// what's wrong with the name shows under it.
private struct PresetNaming: View {
    let error: String?
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SurfaceField(label: "Preset name", text: Binding(get: { actions.presetNameDraft }, set: { actions.presetNameDraft = $0 }),
                             placeholder: "Preset name", fontSize: 12, height: 24, cornerRadius: 6, horizontalPadding: 7,
                             onSubmit: actions.keepPreset)
                SurfaceButton(title: "Cancel", isProminent: false, action: actions.stopNamingPreset)
                SurfaceButton(title: "Keep", action: actions.keepPreset)
            }
            if let error {
                Text(error)
                    .surfaceParagraph(11, lineHeight: 15)
                    .foregroundStyle(tokens.red)
            }
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
    }
}

/// One setting: its name on the left, its control on the right. 28 pt high, 10 pt in.
private struct CustomRow<Control: View>: View {
    let label: String
    @ViewBuilder let control: Control

    init(_ label: String, @ViewBuilder control: () -> Control) {
        self.label = label
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .surfaceFont(13)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            control
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
    }
}

/// Quality: five steps from Smaller to Better.
private struct QualitySlider: View {
    @Binding var steps: Int
    var isDimmed = false

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        HStack(spacing: 6) {
            Text("Smaller")
                .surfaceFont(11)
                .fixedSize()
                .accessibilityHidden(true)
            StepSlider(value: $steps, range: 1...5, label: "Quality", isEnabled: !isDimmed)
                .frame(width: StepSlider.size.width, height: StepSlider.size.height)
            Text("Better")
                .surfaceFont(11)
                .fixedSize()
                .accessibilityHidden(true)
        }
        .foregroundStyle(tokens.fg2)
        .compositingGroup()
        .opacity(isDimmed ? 0.4 : 1)
    }
}
