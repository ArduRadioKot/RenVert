import SwiftUI
import AppKit
#if canImport(RenvertCore)
import RenvertCore
#endif

struct MenuBarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var contentHeight: CGFloat?
    var maxHeight: CGFloat = 600

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
                .padding(.horizontal, MenuMetrics.rowInset)
                .frame(height: 36)

            // Keep one instance of the content so expanding the conversion options
            // can enable scrolling without resetting the options or focus.
            ScrollView {
                menuContent
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height.rounded(.up)
                    } action: { height in
                        contentHeight = height
                    }
            }
            .frame(height: min(contentHeight ?? 100, max(44, maxHeight - MenuMetrics.chromeHeight)))

            Divider()
                .padding(.horizontal, MenuMetrics.rowInset)
                .frame(height: 1)
            footer
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(width: 320)
        .onAppear {
            model.refreshQueue()
            model.refreshHistory()
        }
    }

    private var menuContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccessWarning()
            ErrorBanner()

            if let pending = model.pendingConfirmation {
                ConversionPrompt(pending: pending)
                    .id(pending.id)
                    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
            }

            if !model.activeTasks.isEmpty {
                MenuSection(title: L("In progress")) { activeList }
            }

            MenuSection(title: L("Recent")) { recentList }
            updateRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var activeList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.activeTasks) { task in
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                        .frame(width: 26)
                    Text(task.name)
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        model.cancel(task.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .symbolRenderingMode(.hierarchical)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help(L("Cancel"))
                    .accessibilityLabel(L("Cancel"))
                }
                .padding(.horizontal, MenuMetrics.rowInset)
            }
            if model.activeTasks.count > 1 {
                Button(L("Cancel All"), role: .destructive) { model.cancelAll() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.horizontal, MenuMetrics.rowInset)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 36)
            Text("Renvert")
                .font(.system(size: 15, weight: .semibold))
            Spacer(minLength: 8)
            Toggle(isOn: Binding(
                get: { model.isMonitoring },
                set: { _ in model.toggleMonitoring() }
            )) {
                Text(L("Watch folders"))
            }
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
            .help(model.isMonitoring ? L("Pause Monitoring") : L("Resume Monitoring"))
        }
    }

    @ViewBuilder
    private var updateRow: some View {
        switch model.updatePhase {
        case .available(let update):
            Button {
                model.updates.install(update)
            } label: {
                Label(String(format: L("Update to %@"), update.version), systemImage: "arrow.down.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, MenuMetrics.rowInset)
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Downloading update…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
            }
            .padding(.horizontal, MenuMetrics.rowInset)
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("Installing update…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, MenuMetrics.rowInset)
        default:
            EmptyView()
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            MenuRow(title: L("Settings…"), shortcut: "⌘,") {
                WindowRouter.showSettings()
            }
            MenuRow(title: L("Quit Renvert"), shortcut: "⌘Q") {
                model.quit()
            }
        }
    }

    @ViewBuilder
    private var recentList: some View {
        let recents = Array(model.history.prefix(5))
        if recents.isEmpty {
            Label(L("No recent conversions"), systemImage: "tray")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, MenuMetrics.rowInset)
                .padding(.vertical, 10)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(recents) { record in
                    RecentConversionRow(record: record)
                }
            }
        }
    }
}

/// One finished conversion in the menu bar panel. Swipe left to remove it from the list.
struct RecentConversionRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    let record: HistoryRecord
    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat?
    @StateObject private var trackpad = TrackpadSwipe()

    private let parked: CGFloat = 72
    private let commit: CGFloat = 120

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if offset < 0 {
                    snap(to: 0)
                } else {
                    showInFinder()
                }
            } label: {
                HStack(spacing: 10) {
                    statusIcon
                    VStack(alignment: .leading, spacing: 2) {
                        Text(URL(fileURLWithPath: record.sourcePath).lastPathComponent)
                            .font(.system(size: 13))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(record.error ?? record.targetFormats.joined(separator: ", "))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .gesture(drag)
            .help(L("Show in Finder"))
            if canUndo {
                Button(L("Undo")) { model.undo(record) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .modifier(HoverHighlight())
        .offset(x: offset)
        .overlay(alignment: .trailing) {
            let revealed = max(0, -offset)
            if revealed > 0 {
                Button {
                    model.dismissHistory(record)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: parked)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: revealed, alignment: .leading)
                .background(Color.red, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .clipped()
                .contentShape(Rectangle())
                .accessibilityHidden(revealed < 28)
                .allowsHitTesting(revealed >= 28)
                .accessibilityLabel(L("Remove"))
                .help(L("Remove"))
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                trackpad.arm()
            } else {
                trackpad.disarm()
            }
        }
        .contextMenu {
            Button(L("Show in Finder")) {
                showInFinder()
            }
            if canUndo {
                Button(L("Undo")) { model.undo(record) }
            }
            Button(L("Remove"), role: .destructive) { model.dismissHistory(record) }
        }
        .onAppear { bindTrackpad() }
        .onChange(of: offset) { _, _ in bindTrackpad() }
        .onDisappear { trackpad.disarm() }
    }

    private var canUndo: Bool { record.succeeded && !record.undone && record.backupPath != nil }

    private func showInFinder() {
        model.reveal(record.undone ? record.sourcePath : (record.destinationPaths.first ?? record.sourcePath))
    }

    private func bindTrackpad() {
        trackpad.onChange = { move(to: $0) }
        trackpad.onEnd = { settle($0) }
        trackpad.currentOffset = { offset }
    }

    private func settle(_ width: CGFloat) {
        if width < -commit {
            model.dismissHistory(record)
        } else if width < -36 {
            snap(to: -parked)
        } else {
            snap(to: 0)
        }
    }

    private func move(to position: CGFloat) {
        let overshoot = max(0, -position - commit)
        offset = max(-commit, min(0, position)) - parked * overshoot / (parked + overshoot)
    }

    private func snap(to position: CGFloat) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { offset = position }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                if dragStart == nil {
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragStart = offset
                }
                move(to: (dragStart ?? 0) + value.translation.width)
            }
            .onEnded { value in
                defer { dragStart = nil }
                guard let dragStart else { return }
                settle(dragStart + value.translation.width)
            }
    }

    private var statusIcon: some View {
        let symbol: String
        let tint: Color
        if !record.succeeded {
            symbol = "exclamationmark"
            tint = .red
        } else if record.undone {
            symbol = "arrow.uturn.backward"
            tint = .gray
        } else {
            symbol = "checkmark"
            tint = .accentColor
        }
        return Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.primary)
            .frame(width: 26, height: 26)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
            .accessibilityLabel(record.succeeded ? (record.undone ? L("Conversion undone") : L("Conversion complete")) : L("Conversion failed"))
    }
}

/// Two-finger trackpad swipe. AppKit reports it as a scroll, not a drag.
final class TrackpadSwipe: ObservableObject {
    var onChange: ((CGFloat) -> Void)?
    var onEnd: ((CGFloat) -> Void)?
    var currentOffset: () -> CGFloat = { 0 }

    private var monitor: Any?
    private var base: CGFloat = 0
    private var moved: CGFloat = 0
    private var tracking = false
    private var ignoreMomentum = false

    func arm() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handle(event) ?? event
        }
    }

    func disarm() {
        if tracking {
            tracking = false
            moved = 0
            onEnd?(base)
        }
        ignoreMomentum = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        let trackpad = event.phase != [] || event.momentumPhase != []
        guard trackpad else { return event }

        if event.momentumPhase != [] {
            if ignoreMomentum {
                if event.momentumPhase == .ended { ignoreMomentum = false }
                return nil
            }
            return event
        }

        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        if !tracking {
            guard event.phase == .began || event.phase == .changed, abs(dx) > abs(dy) else { return event }
            tracking = true
            base = currentOffset()
            moved = 0
        }

        // Follow the fingers. Natural scrolling already matches them; the other setting does not.
        let finger = event.isDirectionInvertedFromDevice ? dx : -dx
        moved += finger
        let width = base + moved
        onChange?(width)

        if event.phase == .ended || event.phase == .cancelled {
            tracking = false
            ignoreMomentum = true
            let final = event.phase == .cancelled ? base : width
            moved = 0
            onEnd?(final)
        }
        return nil
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}

enum MenuMetrics {
    static let rowInset: CGFloat = 8
    static let commandHeight: CGFloat = 28
    // Header, separator, two commands, stack spacing and panel padding.
    static let chromeHeight: CGFloat = 36 + 1 + 2 * commandHeight + 3 * 6 + 2 * 8
}

/// Menu section in the style of system menu bar extras: a small caption above flat rows.
struct MenuSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, MenuMetrics.rowInset)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A menu item row: full-width, highlighted while the pointer is over it.
struct MenuRow: View {
    let title: String
    var shortcut: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                Spacer(minLength: 12)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, MenuMetrics.rowInset)
            .frame(height: MenuMetrics.commandHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuCommandStyle())
    }
}

private struct MenuCommandStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                .primary.opacity(configuration.isPressed ? 0.14 : hovering ? 0.07 : 0),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .onHover { hovering = $0 }
    }
}
