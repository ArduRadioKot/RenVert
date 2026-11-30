import SwiftUI
import AppKit
#if canImport(RenvertCore)
import RenvertCore
#endif

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var desktop = true
    @State private var downloads = true
    @State private var documents = true

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    introduction
                    folderSelection
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }

            Button(action: complete) {
                Text(desktop || downloads || documents
                     ? L("Start Watching")
                     : L("Continue Without Folders"))
                    .frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .frame(maxWidth: 460, maxHeight: .infinity)
    }

    private var introduction: some View {
        VStack(spacing: 8) {
            BrandMark(size: 64)
                .accessibilityHidden(true)
            Text(L("Rename to convert"))
                .font(.system(size: 26, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(L("Change a file’s extension in Finder. Renvert converts the actual contents, keeps a backup, and stays in the menu bar."))
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(verbatim: "photo.heic")
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(verbatim: "photo.jpg")
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .combine)
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
    }

    private var folderSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Folders to watch"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 6) {
                folderRow(L("Desktop"), symbol: "menubar.dock.rectangle", isOn: $desktop)
                folderRow(L("Downloads"), symbol: "arrow.down.circle", isOn: $downloads)
                folderRow(L("Documents"), symbol: "doc", isOn: $documents)
            }
            .padding(10)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

            Text(L("macOS may ask for access to the folders you select."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func folderRow(_ title: String, symbol: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(minHeight: 24)
    }

    private func complete() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let selected = [("Desktop", desktop), ("Downloads", downloads), ("Documents", documents)]
        let folders = selected.compactMap { name, isSelected in
            isSelected ? WatchedFolder(path: home.appendingPathComponent(name).path) : nil
        }
        model.completeOnboarding(selected: folders)
        NotificationCenter.default.post(name: .renvertCloseOnboarding, object: nil)
    }
}

struct ConfirmationView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if let pending = model.pendingConfirmation {
                ConversionPrompt(pending: pending)
                    .id(pending.id)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 340)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: ConfirmationHeightKey.self, value: proxy.size.height)
                        }
                    }
            } else {
                Text(L("No pending conversion"))
                    .foregroundStyle(.secondary)
                    .frame(width: 340, height: 80)
            }
        }
        .onPreferenceChange(ConfirmationHeightKey.self) { height in
            guard height > 1 else { return }
            NotificationCenter.default.post(name: .renvertConfirmationHeight, object: height)
        }
    }
}

private struct ConfirmationHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
