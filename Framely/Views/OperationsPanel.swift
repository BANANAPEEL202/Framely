import SwiftUI

/// Editor sheet right column ("Export Dialog Redesign"): output name,
/// format/quality/resolution/fps segmented tracks, audio controls, export
/// button. Sits on its own panel background (Theme.panel, see DetailView).
@MainActor
struct ExportPanel: View {
    @Bindable var model: AppModel
    @Bindable var item: VideoItem
    var fileNameFocused: FocusState<Bool>.Binding
    @State private var audioFormat: AudioFormat = .mp3
    @State private var extractExpanded = false
    @State private var showErrorDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Video settings are irrelevant once Extract Audio is on (that
            // export bypasses the video pipeline entirely), so they're
            // disabled and dimmed rather than left active but meaningless.
            videoSettings
                .disabled(extractExpanded)
                .opacity(extractExpanded ? 0.4 : 1)
                .animation(.easeOut(duration: 0.15), value: extractExpanded)

            extractAudioBox

            if case .failed(let message) = item.state {
                failureBlock(message: message)
            }

            Spacer(minLength: 4)

            VStack(spacing: 6) {
                if model.isBatch {
                    Button(batchReady.count == 1 ? "Export 1 video" : "Export \(batchReady.count) videos") {
                        model.exportBatch()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(batchReady.isEmpty
                              || model.batchItems.contains { $0.state == .loadingMetadata })
                } else {
                    Button("Export Video") { model.process(item) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(extractExpanded || item.state == .loadingMetadata)
                }
                // Fixed-height slot for all three states (remux note / size
                // estimate / nothing): the ±% badge popping in or out while
                // scrubbing the trim slider must never change the panel's
                // size — the window minimum tracks content size, so a
                // transient reflow here visibly resized the whole window.
                Group {
                    if model.isBatch {
                        batchEstimate
                    } else if CommandBuilder.canRemux(item),
                       [.mp4, .mov, .mkv].contains(item.settings.format) {
                        Text("No re-encode needed")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    } else if let estimate = item.estimatedOutputBytes {
                        HStack(spacing: 6) {
                            Text("Est. \(ByteCountFormatter.string(fromByteCount: estimate, countStyle: .file))")
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                            if let pct = sizeChangeText(from: item.metadata.fileSizeBytes, to: estimate) {
                                SizeChangeBadge(text: pct)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 18)
            }
            .opacity(extractExpanded ? 0.4 : 1)
            .animation(.easeOut(duration: 0.15), value: extractExpanded)
        }
        // Batch: whatever is picked here applies to every clip.
        .onChange(of: item.settings) { model.shareSettings(from: item) }
    }

    /// Settings → "Replace the original" (as of when this editor opened).
    /// Batch clips that will actually export (skips unreadable ones).
    private var batchReady: [VideoItem] {
        model.batchItems.filter(\.isReady)
    }

    /// Sum of each clip's own estimate vs. the clips' combined size.
    @ViewBuilder
    private var batchEstimate: some View {
        let clips = batchReady
        let estimates = clips.compactMap(\.estimatedOutputBytes)
        if clips.allSatisfy({ CommandBuilder.canRemux($0) }),
           [.mp4, .mov, .mkv].contains(item.settings.format) {
            Text("No re-encode needed")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
        } else if !clips.isEmpty, estimates.count == clips.count {
            let source = clips.reduce(Int64(0)) { $0 + $1.metadata.fileSizeBytes }
            let estimate = estimates.reduce(0, +)
            HStack(spacing: 6) {
                Text("Est. \(ByteCountFormatter.string(fromByteCount: source, countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: estimate, countStyle: .file))")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                if let pct = sizeChangeText(from: source, to: estimate) {
                    SizeChangeBadge(text: pct)
                }
            }
        }
    }

    /// Batch name field: one suffix added to every clip's own name.
    private var batchNameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "File names")
            HStack(spacing: 4) {
                Text("name")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize()
                TextField("_compressed", text: $model.batchSuffix)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 8)
                    .frame(height: PillRow<OutputFormat>.height)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                    .focused(fileNameFocused)
                Text(".\(item.settings.format.rawValue)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// Collapsed row only — always the same height, so it never pushes the
    /// panel's later content regardless of extractExpanded. The format
    /// picker unfolds downward from the box's bottom edge as an overlay
    /// (floating above whatever the panel shows underneath) rather than
    /// growing the box in place, since that would push later siblings and
    /// resize the window. Visually it's one continuous card though: the
    /// toggle row's bottom corners square off exactly when the picker row
    /// is showing, and the two share the same fill with no gap or shadow
    /// between them, so it reads as the card itself growing taller rather
    /// than a second card appearing below it.
    private var extractAudioBox: some View {
        HStack {
            Text("Extract Audio")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Toggle("", isOn: $extractExpanded)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(Theme.accent)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 9,
                bottomLeadingRadius: extractExpanded ? 0 : 9,
                bottomTrailingRadius: extractExpanded ? 0 : 9,
                topTrailingRadius: 9)
                .fill(Theme.card))
        .overlay(alignment: .bottom) {
            extractAudioReveal
                // Butt directly against the toggle row's bottom edge — no
                // gap — so the fill reads as one uninterrupted card.
                .alignmentGuide(.bottom) { $0[.top] }
        }
        // Draw above the later siblings (failure block, Export button) the
        // picker row hovers over while expanded.
        .zIndex(1)
        // Single animation covering the whole card (corner-radius change
        // included) driven directly off the state, rather than an animated
        // Toggle binding — the binding-animation form only reliably
        // animates the turning-on direction, since the switch's own
        // internal transition can swallow the paired transaction when it
        // flips back off.
        .animation(.easeOut(duration: 0.2), value: extractExpanded)
    }

    /// The audio-format picker + save button: the bottom half of the same
    /// card, growing/shrinking straight down from the toggle row above it
    /// as an actual height reveal (clipped, anchored at the top) rather
    /// than a scale transform, so the pill labels never distort mid-animation.
    private var extractAudioReveal: some View {
        HStack(spacing: 8) {
            PillRow(selection: $audioFormat, options: AudioFormat.allCases) {
                $0.rawValue.uppercased()
            }
            // Height explicitly matched to PillRow.height so it lines up
            // with the selector next to it.
            Button {
                if model.isBatch {
                    model.extractAudioBatch(format: audioFormat)
                } else {
                    model.extractAudio(item, format: audioFormat)
                }
            } label: {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: PillRow<AudioFormat>.height, height: PillRow<AudioFormat>.height)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isBatch
                      ? batchReady.isEmpty || model.batchItems.contains { $0.state == .loadingMetadata }
                      : item.state == .loadingMetadata)
            .help(model.isBatch
                  ? "Save each clip's audio as a separate file"
                  : "Save as a separate audio file")
        }
        .padding(10)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 0, bottomLeadingRadius: 9,
                bottomTrailingRadius: 9, topTrailingRadius: 0)
                .fill(Theme.card))
        .frame(height: extractExpanded ? Self.revealHeight : 0, alignment: .top)
        .clipped()
        .opacity(extractExpanded ? 1 : 0)
        .allowsHitTesting(extractExpanded)
        .animation(.easeOut(duration: 0.2), value: extractExpanded)
    }

    /// PillRow height (36) + the reveal row's own 10pt top/bottom padding.
    private static let revealHeight: CGFloat = PillRow<AudioFormat>.height + 20

    /// File name, Format, Quality, Resolution, Frame rate, Remove Audio —
    /// everything that only matters for a video export, grouped so it can be
    /// disabled/dimmed as one unit when Extract Audio is active.
    private var videoSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Flat, like Format/Quality below — not boxed with its own card,
            // since the name field isn't really a distinct "setting" the way
            // Remove Audio / Extract Audio are.
            if model.isBatch {
                batchNameField
            } else {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "File name")
                HStack(spacing: 4) {
                    // Built inline rather than via FieldStyle: applying the
                    // background after the fixed frame (not before, like
                    // FieldStyle does) is what makes the white fill actually
                    // span the full selector height instead of just centering
                    // a shorter pill inside it. No border, per request.
                    TextField("File name", text: $item.settings.outputName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 8)
                        .frame(height: PillRow<OutputFormat>.height)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                        .focused(fileNameFocused)
                    // Reflects the selected Format live; the actual
                    // extension is still appended by CommandBuilder.
                    Text(".\(item.settings.format.rawValue)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Format")
                PillRow(selection: $item.settings.format, options: OutputFormat.allCases) {
                    $0 == .webm ? "WebM" : $0.rawValue.uppercased()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Quality")
                PillRow(selection: $item.settings.quality, options: QualityPreset.allCases) {
                    $0.display
                }
                if item.settings.quality == .targetSize {
                    HStack(spacing: 6) {
                        Spacer()
                        TextField("MB", value: $item.settings.targetSizeMB,
                                  format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(FieldStyle())
                            .frame(width: 64)
                        Text("MB")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Resolution")
                PillRow(selection: $item.settings.scale, options: ScalePreset.allCases) {
                    $0.rawValue
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Frame rate")
                PillRow(selection: $item.settings.fps, options: FPSPreset.allCases) {
                    $0.rawValue
                }
            }

            // Remove Audio mutes the video export; Extract Audio (below,
            // never disabled) is a fully separate action that saves the
            // track as its own file.
            BorderedBox {
                HStack {
                    Text("Remove audio")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Toggle("", isOn: $item.settings.removeAudio)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .tint(Theme.accent)
                }
            }
        }
    }

    // "Export failed · show details" text row, expanding to a gray details box.
    private func failureBlock(message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Export failed")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.dangerText)
                Button(showErrorDetails ? "hide details" : "show details") {
                    showErrorDetails.toggle()
                }
                .buttonStyle(LinkButtonStyle())
                .underline()
            }
            if showErrorDetails {
                ScrollView {
                    Text(message)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 100)
                .padding(9)
                .background(Theme.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
