import SwiftUI
import AppKit
import ImageIO
#if canImport(RenvertCore)
import RenvertCore
#endif

/// The conversion question, used by the floating panel and the menu bar.
struct ConversionPrompt: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let pending: PendingConversion
    @State private var settingsOpen = false
    @State private var thumbnail: CGImage?
    @State private var fileSize: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            fileIdentity
            formatFlow

            VStack(alignment: .leading, spacing: 10) {
                Toggle(L("Keep original file"), isOn: Binding(
                    get: { pending.keepOriginal },
                    set: { model.setKeepOriginal($0) }
                ))
                .toggleStyle(.checkbox)

                if showsQuality || !otherFlags.isEmpty {
                    DisclosureGroup(L("Conversion settings"), isExpanded: $settingsOpen) {
                        settingsBody
                            .padding(.top, 8)
                    }
                }
            }
            actions
        }
        .padding(16)
        .task(id: pending.id) { await loadFilePreview() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(L("Convert this file?"))
                .font(.system(size: 16, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button(exclusionTitle) { model.excludePendingFolder() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 17))
                    .frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L("More Options"))
            .help(L("More Options"))
        }
    }

    private var fileIdentity: some View {
        VStack(spacing: 8) {
            filePreview
            VStack(spacing: 3) {
                Text(pending.commandURL.lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(pending.commandURL.lastPathComponent)
                if let fileSize {
                    Text(fileSize.formatted(.byteCount(style: .file).locale(Localization.locale)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
    }

    private var filePreview: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: previewSymbol)
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 96, height: 96)
        .background(.primary.opacity(0.06), in: shape)
        .clipShape(shape)
        .overlay {
            if thumbnail != nil {
                shape.strokeBorder((colorScheme == .dark ? Color.white : .black).opacity(0.10))
            }
        }
        .accessibilityHidden(true)
    }

    private var previewSymbol: String {
        switch FormatRegistry.descriptor(for: pending.detected.id).category {
        case .image: "photo"
        case .audio: "waveform"
        case .video: "film"
        case .folder: "folder"
        default: "doc"
        }
    }

    private var formatFlow: some View {
        let source = pending.detected.id.rawValue.uppercased()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                formatValue(L("Source format"), value: source)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                formatArrow("arrow.right")
                Spacer(minLength: 0)
                formatValue(L("Result"), value: expectedName)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 6) {
                formatValue(L("Source format"), value: source)
                formatArrow("arrow.down")
                formatValue(L("Result"), value: expectedName)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
    }

    private func formatValue(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func formatArrow(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(L("Skip")) { model.declinePending() }
                .buttonStyle(.bordered)
                .fixedSize()
            Button {
                model.confirmPending()
            } label: {
                Text(L("Convert Now"))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            // The popover can be clicked even while Finder keeps keyboard focus.
            .environment(\.appearsActive, true)
        }
        .controlSize(.large)
    }

    private var expectedName: String {
        let names = pending.command.outputs.map { $0.format.rawValue.uppercased() }
        return names.isEmpty ? pending.detected.id.rawValue.uppercased() : names.joined(separator: ", ")
    }

    private var exclusionTitle: String {
        let path = pending.commandURL.deletingLastPathComponent().path
        return String(format: L("Exclude \"%@\""), (path as NSString).abbreviatingWithTildeInPath)
    }

    private var showsQuality: Bool {
        pending.command.outputs.contains { spec in
            FormatRegistry.descriptor(for: spec.format).category == .image || spec.format == .pdf
        }
    }

    private var qualityPercent: Int {
        for spec in pending.command.outputs {
            if let value = spec.quality() { return value }
        }
        let usesWebP = pending.command.outputs.contains { $0.format == .webp }
        let fraction = usesWebP ? model.settings.conversion.webpQuality : model.settings.conversion.jpegQuality
        return Int((fraction * 100).rounded())
    }

    private var otherFlags: [String] {
        var seen: [String] = []
        for spec in pending.command.outputs {
            for modifier in spec.modifiers {
                if showsQuality, case .quality = modifier { continue }
                let label = modifier.shortLabel
                if !seen.contains(label) { seen.append(label) }
            }
        }
        return seen
    }

    private var settingsBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsQuality {
                let percentage = Double(qualityPercent) / 100
                let formattedQuality = percentage.formatted(.percent.locale(Localization.locale))
                HStack(spacing: 8) {
                    Slider(value: Binding(
                        get: { Double(qualityPercent) },
                        set: { model.setPendingQuality(Int($0.rounded())) }
                    ), in: 1...100) {
                        Text(L("Quality"))
                    }
                    .accessibilityValue(formattedQuality)
                    Text(formattedQuality)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                        .fixedSize()
                }
            }
            if !otherFlags.isEmpty {
                Text(otherFlags.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func loadFilePreview() async {
        let url = pending.commandURL
        let detected = pending.detected.id
        guard detected != .folder else { return }
        let shouldLoadImage = FormatRegistry.descriptor(for: detected).category == .image
        let result = await Task.detached(priority: .utility) {
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init)
            let image = shouldLoadImage ? Self.makeThumbnail(at: url) : nil
            return (image, size)
        }.value
        guard !Task.isCancelled else { return }
        thumbnail = result.0
        fileSize = result.1
    }

    nonisolated private static func makeThumbnail(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(
            url as CFURL,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }

        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256,
        ] as CFDictionary)
    }
}
