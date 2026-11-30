import SwiftUI
import AppKit
import ImageIO
#if canImport(RenvertCore)
import RenvertCore
#endif

/// The conversion question, used by the floating panel and the menu bar.
struct ConversionPrompt: View {
    @EnvironmentObject private var model: AppModel
    let pending: PendingConversion
    @State private var settingsOpen = false
    @State private var thumbnail: CGImage?
    @State private var fileSize: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                filePreview
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Convert this file?"))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(pending.commandURL.lastPathComponent)
                        .font(.callout)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .help(pending.commandURL.lastPathComponent)
                    if let fileSize {
                        Text(fileSize.formatted(.byteCount(style: .file).locale(Localization.locale)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 6) {
                formatRow(L("Source format"), value: pending.detected.id.rawValue.uppercased())
                formatRow(L("Output formats"), value: expectedName)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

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

            HStack(spacing: 8) {
                Menu {
                    Button(exclusionTitle) { model.excludePendingFolder() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(L("More Options"))
                .help(L("More Options"))

                Spacer(minLength: 0)
                Button(L("Skip")) { model.declinePending() }
                    .buttonStyle(.bordered)
                Button(L("Convert Now")) { model.confirmPending() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .task(id: pending.id) { await loadFilePreview() }
    }

    private var filePreview: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: pending.detected.id == .folder ? "folder" : "doc")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 48, height: 48)
        .background(.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }

    private func formatRow(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .fontWeight(.semibold)
                .multilineTextAlignment(.trailing)
                .layoutPriority(1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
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
            kCGImageSourceThumbnailMaxPixelSize: 128,
        ] as CFDictionary)
    }
}
