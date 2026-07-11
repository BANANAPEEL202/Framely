import SwiftUI

/// Right card: stats, format/quality/resolution/fps pills, audio toggle, export.
struct ExportPanel: View {
    @Bindable var model: AppModel
    @Bindable var item: VideoItem
    @State private var audioFormat: AudioFormat = .m4a
    @State private var showErrorDetails = false

    private var isRunning: Bool {
        if case .running = item.state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            statsCard

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Output name")
                TextField(defaultOutputName, text: $item.settings.outputName)
                    .textFieldStyle(FieldStyle())
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Format")
                PillRow(selection: $item.settings.format, options: OutputFormat.allCases) {
                    $0 == .webm ? "WebM" : $0.rawValue.uppercased()
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Quality")
                PillRow(selection: $item.settings.quality, options: QualityPreset.allCases) {
                    $0.display
                }
                if item.settings.quality == .targetSize {
                    HStack(spacing: 6) {
                        Text("Target")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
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

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Resolution")
                    PillColumn(selection: $item.settings.scale, options: ScalePreset.allCases) {
                        $0.rawValue
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Frame rate")
                    PillColumn(selection: $item.settings.fps, options: FPSPreset.allCases) {
                        $0.rawValue
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Remove audio")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Toggle("", isOn: $item.settings.removeAudio)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .tint(Theme.accent)
                }
                // Offer to save the removed track as its own file.
                if item.settings.removeAudio {
                    HStack(spacing: 8) {
                        PillRow(selection: $audioFormat, options: AudioFormat.allCases) {
                            $0.rawValue.uppercased()
                        }
                        Button {
                            model.extractAudio(item, format: audioFormat)
                        } label: {
                            Label("Extract", systemImage: "waveform")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(item.state == .loadingMetadata)
                    }
                }
            }

            if case .failed(let message) = item.state {
                failureBlock(message: message)
            }

            Spacer(minLength: 0)

            if isRunning {
                VStack(spacing: 8) {
                    if case .running(let progress) = item.state {
                        HStack(spacing: 10) {
                            BarProgress(value: progress.fraction)
                            Text("\(Int(progress.fraction * 100))%")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if let detail = progress.detailText {
                            Text(detail)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    Button("Cancel") { model.cancel(item) }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 10) {
                    Button("Export Video") { model.process(item) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(item.state == .loadingMetadata)
                    if CommandBuilder.canRemux(item),
                       [.mp4, .mov, .mkv].contains(item.settings.format) {
                        Text("no re-encode needed — near-instant")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                    } else if let estimate = item.estimatedOutputBytes {
                        Text("estimated \(ByteCountFormatter.string(fromByteCount: estimate, countStyle: .file))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var defaultOutputName: String {
        item.url.deletingPathExtension().lastPathComponent + "_processed"
    }

    /// Two-line stats card like the mockup: bold values, secondary separators.
    private var statsCard: some View {
        let m = item.metadata
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                stat(m.fileType)
                sep(" · ")
                stat(m.fileSizeText)
                sep("   ")
                stat(m.durationText)
                sep(" · ")
                stat(m.fpsText)
            }
            HStack(spacing: 0) {
                stat(m.resolutionText)
                sep(" · ")
                stat(m.videoCodec)
                sep(" ")
                stat(m.bitrateText)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.inset.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }

    private func stat(_ value: String) -> Text {
        Text(value)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
    }

    private func sep(_ s: String) -> Text {
        Text(s)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textSecondary)
    }

    private func failureBlock(message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Export failed")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                Button(showErrorDetails ? "hide details" : "show details") {
                    showErrorDetails.toggle()
                }
                .buttonStyle(LinkButtonStyle())
            }
            if showErrorDetails {
                Text(message)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}
