import AppKit
import SwiftUI

private struct AppLanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .system
}

private struct ChartPaletteEnvironmentKey: EnvironmentKey {
    static let defaultValue: ChartPalettePreset = .morandiClassic
}

extension EnvironmentValues {
    var appLanguage: AppLanguage {
        get { self[AppLanguageEnvironmentKey.self] }
        set { self[AppLanguageEnvironmentKey.self] = newValue }
    }

    var chartPalette: ChartPalettePreset {
        get { self[ChartPaletteEnvironmentKey.self] }
        set { self[ChartPaletteEnvironmentKey.self] = newValue }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    init(
        material: NSVisualEffectView.Material = .sidebar,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.material = material
        self.blendingMode = blendingMode
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != .followsWindowActiveState {
            nsView.state = .followsWindowActiveState
        }
    }
}

/// Single-pass two-column layout with a fixed trailing column and equalized row height.
/// Avoids the multi-pass ideal-size probing of `HStack.fixedSize(horizontal: false, vertical: true)`
/// during continuous width animations (e.g. sidebar collapse/expand).
struct EqualHeightTwoColumnLayout: Layout {
    var spacing: CGFloat = 12
    var trailingWidth: CGFloat = 230

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        let totalWidth = proposal.width ?? (trailingWidth * 2 + spacing)
        let leadingWidth = max(0, totalWidth - trailingWidth - spacing)
        let leadingHeight = subviews[0].sizeThatFits(ProposedViewSize(width: leadingWidth, height: nil)).height
        let trailingHeight = subviews[1].sizeThatFits(ProposedViewSize(width: trailingWidth, height: nil)).height
        return CGSize(width: totalWidth, height: max(leadingHeight, trailingHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let leadingWidth = max(0, bounds.width - trailingWidth - spacing)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: leadingWidth, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + leadingWidth + spacing, y: bounds.minY),
            proposal: ProposedViewSize(width: trailingWidth, height: bounds.height)
        )
    }
}

/// Lightweight rounded-bezel `NSTextField` wrapper that implements `sizeThatFits`
/// directly so continuous width animations do not re-run AppKit Auto Layout passes.
struct PilotTextField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String

    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(frame: .zero)
        field.placeholderString = placeholder
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.stringValue = text
        field.isEnabled = isEnabled
        context.coordinator.lastSyncedText = text
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.text = $text
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
        if nsView.isEnabled != isEnabled {
            nsView.isEnabled = isEnabled
        }
        if text != context.coordinator.lastSyncedText || (nsView.currentEditor() == nil && nsView.stringValue != text) {
            nsView.stringValue = text
            context.coordinator.lastSyncedText = text
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: 22)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var lastSyncedText = ""

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let next = field.stringValue
            lastSyncedText = next
            if text.wrappedValue != next {
                text.wrappedValue = next
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:))
                || commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

/// Proportional search input styled to match Pilot's subtle rounded controls,
/// with leading magnifying glass icon and trailing clear button.
struct PilotSearchField: View {
    let placeholder: String
    @Binding var text: String
    var height: CGFloat = 24

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isFocused ? Color.accentColor : Color.secondary.opacity(0.75))

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .focused($isFocused)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(controlFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(controlStroke, lineWidth: isFocused ? 1 : 0.75)
        )
        .opacity(isEnabled ? 1 : 0.5)
        .onHover { isHovered = $0 }
    }

    private var controlFill: Color {
        if colorScheme == .dark {
            return (isHovered || isFocused) ? Color.white.opacity(0.12) : Color.white.opacity(0.08)
        }
        return Color(NSColor.controlBackgroundColor)
    }

    private var controlStroke: Color {
        if isFocused {
            return Color.accentColor.opacity(0.65)
        }
        return Color.primary.opacity(
            isHovered
                ? (colorScheme == .dark ? 0.28 : 0.22)
                : (colorScheme == .dark ? 0.20 : 0.14)
        )
    }
}

/// Lightweight integer port `NSTextField` wrapper avoiding `NumberFormatStyle`
/// overhead during continuous width animations while preserving live numeric sync.
struct PilotPortTextField: NSViewRepresentable {
    let placeholder: String
    @Binding var value: Int

    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(value: $value)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(frame: .zero)
        field.placeholderString = placeholder
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.stringValue = String(value)
        field.isEnabled = isEnabled
        context.coordinator.lastSyncedValue = value
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.value = $value
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
        if nsView.isEnabled != isEnabled {
            nsView.isEnabled = isEnabled
        }
        let targetString = String(value)
        if value != context.coordinator.lastSyncedValue || (nsView.currentEditor() == nil && nsView.stringValue != targetString) {
            nsView.stringValue = targetString
            context.coordinator.lastSyncedValue = value
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: 22)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var value: Binding<Int>
        var lastSyncedValue: Int = 0

        init(value: Binding<Int>) {
            self.value = value
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = Int(trimmed) {
                lastSyncedValue = parsed
                if value.wrappedValue != parsed {
                    value.wrappedValue = parsed
                }
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = Int(trimmed) {
                lastSyncedValue = parsed
                if value.wrappedValue != parsed {
                    value.wrappedValue = parsed
                }
                field.stringValue = String(parsed)
            } else {
                let current = value.wrappedValue
                lastSyncedValue = current
                field.stringValue = String(current)
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:))
                || commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

/// Pure-SwiftUI pop-up button that constructs and pops up a native `NSMenu` only on click,
/// avoiding permanent `NSPopUpButton` Auto Layout / CoreUI redraws during width animations.
struct PilotPresetMenuButton: View {
    struct Option: Equatable {
        let id: String
        let shortTitle: String
        let fullTitle: String
    }

    private final class FrameBox {
        var rect: CGRect = .zero
    }

    private final class MenuActionTarget: NSObject {
        let onSelect: (String) -> Void
        init(onSelect: @escaping (String) -> Void) {
            self.onSelect = onSelect
        }

        @objc func handleSelect(_ sender: NSMenuItem) {
            guard let id = sender.representedObject as? String, id != "custom" else { return }
            onSelect(id)
        }
    }

    let options: [Option]
    let selectedId: String
    let customTitle: String
    let onSelect: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    @State private var frameBox = FrameBox()

    private var selectedOption: Option? {
        options.first(where: { $0.id == selectedId })
    }

    private var selectedShortTitle: String {
        selectedOption?.shortTitle ?? customTitle
    }

    private var selectedFullTitle: String {
        selectedOption?.fullTitle ?? customTitle
    }

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 6) {
                Text(selectedShortTitle)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(controlFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(controlStroke, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .help(selectedFullTitle)
        .onHover { hovering in
            isHovered = hovering
        }
        .background(
            GeometryReader { geo -> Color in
                frameBox.rect = geo.frame(in: .global)
                return Color.clear
            }
        )
    }

    private var controlFill: Color {
        if colorScheme == .dark {
            return isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.09)
        }
        return isHovered ? Color(NSColor.controlBackgroundColor).opacity(0.92) : Color(NSColor.controlBackgroundColor)
    }

    private var controlStroke: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.16)
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let target = MenuActionTarget(onSelect: onSelect)

        for opt in options {
            let item = NSMenuItem(
                title: opt.fullTitle,
                action: #selector(MenuActionTarget.handleSelect(_:)),
                keyEquivalent: ""
            )
            item.target = target
            item.representedObject = opt.id
            item.state = (opt.id == selectedId) ? .on : .off
            menu.addItem(item)
        }

        if selectedId == "custom" {
            menu.addItem(.separator())
            let customItem = NSMenuItem(title: customTitle, action: nil, keyEquivalent: "")
            customItem.representedObject = "custom"
            customItem.isEnabled = false
            customItem.state = .on
            menu.addItem(customItem)
        }

        menu.minimumWidth = max(140, frameBox.rect.width)

        withExtendedLifetime(target) {
            if let contentView = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentView, frameBox.rect.width > 0 {
                let y = contentView.isFlipped
                    ? (frameBox.rect.maxY + 2)
                    : (contentView.bounds.height - frameBox.rect.maxY - 2)
                menu.popUp(positioning: nil, at: NSPoint(x: frameBox.rect.minX, y: y), in: contentView)
            } else {
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            }
        }
    }
}

/// Generic pure-SwiftUI pop-up menu button matching `PilotPresetMenuButton`
/// (neutral surface, 0.75pt subtle border, muted trailing chevron — uses `Button` + native `NSMenu`
/// so macOS SwiftUI never strips custom backgrounds, borders, or layout).
struct PilotMenuButton<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    private final class FrameBox {
        var rect: CGRect = .zero
    }

    private final class MenuActionTarget: NSObject {
        let onSelectIndex: (Int) -> Void
        init(onSelectIndex: @escaping (Int) -> Void) {
            self.onSelectIndex = onSelectIndex
        }

        @objc func handleSelect(_ sender: NSMenuItem) {
            onSelectIndex(sender.tag)
        }
    }

    let options: [Option]
    @Binding var selection: Value
    var height: CGFloat = 24

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    @State private var frameBox = FrameBox()

    private var selectedTitle: String {
        options.first(where: { $0.value == selection })?.title ?? ""
    }

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 6) {
                Text(selectedTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(controlFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(controlStroke, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .onHover { isHovered = $0 }
        .background(
            GeometryReader { geo -> Color in
                frameBox.rect = geo.frame(in: .global)
                return Color.clear
            }
        )
    }

    private var controlFill: Color {
        if colorScheme == .dark {
            return isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.09)
        }
        return isHovered ? Color(NSColor.controlBackgroundColor).opacity(0.90) : Color(NSColor.controlBackgroundColor)
    }

    private var controlStroke: Color {
        Color.primary.opacity(
            isHovered
                ? (colorScheme == .dark ? 0.28 : 0.22)
                : (colorScheme == .dark ? 0.20 : 0.15)
        )
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let currentOptions = options
        let target = MenuActionTarget { index in
            guard currentOptions.indices.contains(index) else { return }
            selection = currentOptions[index].value
        }

        for (index, option) in currentOptions.enumerated() {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(MenuActionTarget.handleSelect(_:)),
                keyEquivalent: ""
            )
            item.target = target
            item.tag = index
            item.state = (option.value == selection) ? .on : .off
            menu.addItem(item)
        }

        menu.minimumWidth = max(124, frameBox.rect.width)

        withExtendedLifetime(target) {
            if let contentView = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentView, frameBox.rect.width > 0 {
                let y = contentView.isFlipped
                    ? (frameBox.rect.maxY + 2)
                    : (contentView.bounds.height - frameBox.rect.maxY - 2)
                menu.popUp(positioning: nil, at: NSPoint(x: frameBox.rect.minX, y: y), in: contentView)
            } else {
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            }
        }
    }
}

/// Entry definition for `PilotPopupMenuButton`.
enum PilotPopupMenuEntry {
    case action(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        tint: Color? = nil,
        isChecked: Bool = false,
        isDisabled: Bool = false,
        isDestructive: Bool = false,
        handler: () -> Void
    )
    case separator
}

/// Pure-SwiftUI button styled with `PilotSubtleButtonStyle` that presents a crisp
/// SwiftUI `.popover` action list with guaranteed SF Symbols icon + text, optional subtitles,
/// red destructive rows, and hover states across all macOS versions.
struct PilotPopupMenuButton<Label: View>: View {
    let entries: () -> [PilotPopupMenuEntry]
    var buttonStyle: PilotSubtleButtonStyle = PilotSubtleButtonStyle(size: .compact)
    var alignTrailing: Bool = false
    var minimumMenuWidth: CGFloat = 176
    @ViewBuilder let label: () -> Label

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            label()
        }
        .buttonStyle(buttonStyle)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            let built = entries()
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(built.enumerated()), id: \.offset) { _, entry in
                    switch entry {
                    case .separator:
                        Divider()
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                    case .action(let title, let subtitle, let systemImage, let tint, let isChecked, let isDisabled, let isDestructive, let handler):
                        PilotPopupMenuRow(
                            title: title,
                            subtitle: subtitle,
                            systemImage: systemImage,
                            tint: tint,
                            isChecked: isChecked,
                            isDisabled: isDisabled,
                            isDestructive: isDestructive
                        ) {
                            isPresented = false
                            DispatchQueue.main.async {
                                handler()
                            }
                        }
                    }
                }
            }
            .padding(6)
            .frame(minWidth: minimumMenuWidth, alignment: .leading)
        }
    }
}

private struct PilotPopupMenuRow: View {
    let title: String
    let subtitle: String?
    let systemImage: String?
    let tint: Color?
    let isChecked: Bool
    let isDisabled: Bool
    let isDestructive: Bool
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var iconColor: Color {
        if isDisabled { return .secondary.opacity(0.6) }
        if isDestructive { return .red }
        if let tint { return tint }
        return isHovered ? .primary : .secondary
    }

    private var titleColor: Color {
        if isDisabled { return .secondary }
        if isDestructive { return .red }
        return .primary
    }

    private var hoverFill: Color {
        guard isHovered && !isDisabled else { return .clear }
        if isDestructive {
            return Color.red.opacity(colorScheme == .dark ? 0.16 : 0.10)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.07)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: subtitle == nil ? .center : .top, spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(iconColor)
                        .frame(width: 16, height: 16)
                        .padding(.top, subtitle == nil ? 0 : 1)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12, weight: (tint != nil || isChecked) ? .semibold : .regular))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                if isChecked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(tint ?? Color.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hoverFill)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.58 : 1.0)
        .onHover { isHovered = $0 }
    }
}

/// Lightweight pure-SwiftUI segmented control. Native `NSSegmentedControl` re-measures its
/// segments on every width change, which made the sidebar collapse animation stutter.
struct PilotSegmentedControl<Value: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    let options: [(label: String, value: Value)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isSelected = option.value == selection
                Button {
                    if !isSelected {
                        withAnimation(.easeOut(duration: 0.12)) {
                            selection = option.value
                        }
                    }
                } label: {
                    Text(option.label)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? selectedFill : Color.clear)
                                .shadow(
                                    color: Color.black.opacity(isSelected ? 0.14 : 0),
                                    radius: 0.6,
                                    x: 0,
                                    y: 0.5
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07))
        )
        .accessibilityElement(children: .contain)
    }

    private var selectedFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.2) : Color.white
    }
}

/// Pre-renders (scales + rounds + shadows) an app icon once so SwiftUI only blits a
/// small bitmap per frame instead of re-scaling a 1024px icns and re-running offscreen shadow passes.
enum PilotIconCache {
    static let margin: CGFloat = 8
    private static var cache: [String: NSImage] = [:]

    /// Returned image has logical size `side + 2 * margin`; display it with `.padding(-margin)` to keep layout at `side`.
    static func baked(
        _ image: NSImage,
        key: String,
        side: CGFloat,
        cornerRadius: CGFloat,
        shadowBlur: CGFloat,
        shadowYOffset: CGFloat,
        shadowAlpha: CGFloat
    ) -> NSImage {
        let cacheKey = "\(key)-\(Int(side))"
        if let hit = cache[cacheKey] { return hit }

        let total = side + margin * 2
        let size = NSSize(width: total, height: total)
        let scale: CGFloat = 2
        let px = Int(total * scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: px,
            pixelsHigh: px,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return image
        }
        rep.size = size

        let iconRect = NSRect(x: margin, y: margin, width: side, height: side)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        // Bitmap contexts are addressed in pixels; scale so we can keep drawing in points.
        cg.scaleBy(x: scale, y: scale)

        let path = CGPath(
            roundedRect: iconRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        cg.saveGState()
        // CG shadow parameters are not affected by the CTM, so pre-multiply by scale.
        cg.setShadow(
            offset: CGSize(width: 0, height: -shadowYOffset * scale),
            blur: shadowBlur * scale,
            color: NSColor.black.withAlphaComponent(shadowAlpha).cgColor
        )
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        image.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1)
        cg.restoreGState()          // drop the clip before closing the layer so the shadow is not clipped
        cg.endTransparencyLayer()
        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: size)
        out.addRepresentation(rep)
        cache[cacheKey] = out
        return out
    }
}

struct PilotCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let padding: CGFloat
    private let accentTint: Color?
    private let fillHeight: Bool
    @ViewBuilder private let content: () -> Content

    init(
        padding: CGFloat = 14,
        accentTint: Color? = nil,
        fillHeight: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.padding = padding
        self.accentTint = accentTint
        self.fillHeight = fillHeight
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(
                maxWidth: .infinity,
                maxHeight: fillHeight ? .infinity : nil,
                alignment: fillHeight ? .topLeading : .leading
            )
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(surfaceFill)
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.05),
                        radius: 8,
                        x: 0,
                        y: 2
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(borderStroke, lineWidth: 1)
            )
    }

    private var surfaceFill: some ShapeStyle {
        let base = colorScheme == .dark
            ? Color(NSColor.controlBackgroundColor).opacity(0.92)
            : Color(NSColor.windowBackgroundColor).opacity(0.96)
        if let accentTint {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        accentTint.opacity(colorScheme == .dark ? 0.12 : 0.06),
                        base
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        return AnyShapeStyle(base)
    }

    private var borderStroke: Color {
        if let accentTint {
            return accentTint.opacity(colorScheme == .dark ? 0.28 : 0.22)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
    }
}

struct PilotRecessedBox<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let padding: CGFloat
    @ViewBuilder private let content: () -> Content

    init(padding: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06), lineWidth: 1)
            )
    }
}

struct PilotStatusPill: View {
    let text: String
    let color: Color
    var showDot: Bool = true
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            } else if showDot {
                Circle()
                    .fill(color)
                    .frame(width: 6.5, height: 6.5)
            }
            Text(text)
                .font(.caption.weight(.medium))
                .fontDesign(.rounded)
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.24), lineWidth: 1)
        )
    }
}

struct PilotMetricTile: View {
    let title: String
    let value: String
    let subtitle: String
    var icon: String? = nil
    var tint: Color = .accentColor
    var compact: Bool = false
    var valueBadge: String? = nil
    var valueBadgeTint: Color? = nil
    var tooltip: String? = nil

    var body: some View {
        PilotCard(padding: compact ? 9 : 12) {
            VStack(alignment: .leading, spacing: compact ? 3 : 5) {
                HStack(spacing: compact ? 5 : 6) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: compact ? 9.5 : 10, weight: .semibold))
                            .foregroundStyle(tint)
                            .frame(width: compact ? 16 : 18, height: compact ? 16 : 18)
                            .background(tint.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: compact ? 4.5 : 5, style: .continuous))
                    }
                    Text(title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value)
                        .font(.system(compact ? .headline : .title3, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)

                    if let valueBadge, !valueBadge.isEmpty {
                        let badgeColor = valueBadgeTint ?? tint
                        Text(valueBadge)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(badgeColor.opacity(0.14)))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
        }
        .help(tooltip ?? "")
    }
}

struct PilotRingGauge: View {
    let fraction: Double
    let tint: Color
    var size: CGFloat = 68
    var lineWidth: CGFloat = 6.5

    private var clamped: Double {
        min(max(fraction, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(
                        colors: [tint.opacity(0.75), tint],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.35), value: clamped)

            Text("\(Int((clamped * 100).rounded()))%")
                .font(.system(size: size * 0.23, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(width: size, height: size)
    }
}

struct PilotLinearBar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 7

    private var clamped: Double {
        min(max(fraction, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.8), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: clamped > 0 ? max(height, geo.size.width * clamped) : 0)
                    .animation(.easeOut(duration: 0.25), value: clamped)
            }
        }
        .frame(height: height)
    }
}

struct PilotHealthChainView: View {
    @Environment(\.appLanguage) private var lang
    let report: ProxyHealthReport
    let config: ProxyConfig

    var body: some View {
        HStack(spacing: 6) {
            stepNode(
                label: "1. TCP",
                detail: ":\(config.hookPort)",
                passed: report.level == .checking ? nil : report.tcpReachable
            )
            arrowSeparator
            stepNode(
                label: "2. SOCKS5",
                detail: "05 01 00",
                passed: report.level == .checking ? nil : report.socks5HandshakeOK
            )
            arrowSeparator
            stepNode(
                label: L10n.t("3. 外网", "3. Net", lang),
                detail: (report.internetReachable == true ? report.latencyMs.map { "\($0) ms" } : nil) ?? "204",
                passed: report.level == .checking ? nil : report.internetReachable
            )
            arrowSeparator
            stepNode(
                label: "ENV",
                detail: "\(config.envScheme):\(config.envPort)",
                passed: report.level == .checking ? nil : report.envPortReachable
            )
        }
    }

    private var arrowSeparator: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(.tertiary)
    }

    private func stepNode(label: String, detail: String, passed: Bool?) -> some View {
        let color: Color = {
            guard let passed else { return .secondary }
            return passed ? .green : .red
        }()
        let icon: String = {
            guard let passed else { return "circle.dotted" }
            return passed ? "checkmark.circle.fill" : "xmark.circle.fill"
        }()

        return HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)

            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(passed == nil ? 0.06 : 0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(color.opacity(passed == nil ? 0.14 : 0.22), lineWidth: 1)
        )
    }
}

struct PilotAmbientBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color = .accentColor

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(NSColor.windowBackgroundColor)

            RadialGradient(
                colors: [
                    tint.opacity(colorScheme == .dark ? 0.10 : 0.06),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 420
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

enum PilotMorandiPalette {
    static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }

    static func heatmapColor(
        level: Int,
        preset: ChartPalettePreset = .morandiClassic,
        colorScheme: ColorScheme
    ) -> Color {
        if preset == .systemVibrant {
            switch level {
            case 0: return Color.primary.opacity(0.07)
            case 1: return Color.green.opacity(0.28)
            case 2: return Color.green.opacity(0.50)
            case 3: return Color.green.opacity(0.75)
            default: return Color.green
            }
        }
        let stops: [UInt32]
        switch preset {
        case .morandiClassic:
            stops = colorScheme == .dark
                ? [0x282B2E, 0x2F3C34, 0x43594B, 0x5F7C6A, 0x84A38E]
                : [0xECEEEB, 0xD6E0D6, 0xB1C4B3, 0x8BA690, 0x62806A]
        case .morandiWarm:
            stops = colorScheme == .dark
                ? [0x2B2928, 0x43362F, 0x634B3E, 0x8A6856, 0xB58C76]
                : [0xEEEAE5, 0xE4D2C5, 0xD4B49D, 0xC09378, 0xA37258]
        case .morandiNordic:
            stops = colorScheme == .dark
                ? [0x262A2F, 0x2B3844, 0x3C5266, 0x57758F, 0x7C9CB8]
                : [0xEBEEF1, 0xCFDCE6, 0xA8BFD1, 0x809FB7, 0x5C7D96]
        case .systemVibrant:
            stops = []
        }
        let idx = min(max(level, 0), stops.count - 1)
        return hex(stops[idx])
    }

    static func trendBarGradient(
        preset: ChartPalettePreset = .morandiClassic,
        colorScheme: ColorScheme,
        isHighlighted: Bool = false
    ) -> LinearGradient {
        if preset == .systemVibrant {
            return LinearGradient(
                colors: [
                    Color.accentColor.opacity(isHighlighted ? 0.82 : 0.65),
                    Color.accentColor
                ],
                startPoint: .bottom,
                endPoint: .top
            )
        }
        let bottom: UInt32
        let top: UInt32
        switch preset {
        case .morandiClassic:
            if colorScheme == .dark {
                bottom = isHighlighted ? 0x617A91 : 0x4D6275
                top = isHighlighted ? 0x9BB5CD : 0x85A1BA
            } else {
                bottom = isHighlighted ? 0x91A8BD : 0xA6B8C9
                top = isHighlighted ? 0x5B768F : 0x6F8AA3
            }
        case .morandiWarm:
            if colorScheme == .dark {
                bottom = isHighlighted ? 0x726458 : 0x5E5248
                top = isHighlighted ? 0xC2B09F : 0xAD9987
            } else {
                bottom = isHighlighted ? 0xB8A592 : 0xCABAA9
                top = isHighlighted ? 0x887361 : 0x9D8876
            }
        case .morandiNordic:
            if colorScheme == .dark {
                bottom = isHighlighted ? 0x55716F : 0x445C5A
                top = isHighlighted ? 0x9BBDBB : 0x84A8A6
            } else {
                bottom = isHighlighted ? 0x8EACA9 : 0xA5BEBC
                top = isHighlighted ? 0x5A7C7A : 0x6E918F
            }
        case .systemVibrant:
            bottom = 0
            top = 0
        }
        return LinearGradient(
            colors: [hex(bottom), hex(top)],
            startPoint: .bottom,
            endPoint: .top
        )
    }

    static func chartSeries(
        preset: ChartPalettePreset = .morandiClassic,
        colorScheme: ColorScheme
    ) -> [Color] {
        switch preset {
        case .morandiClassic:
            let values: [UInt32] = colorScheme == .dark
                ? [0x8AA3BC, 0x9CB39E, 0xD4B096, 0xB5A2BA, 0xD1A1A6, 0x91B3B5]
                : [0x748DA6, 0x8CA38E, 0xC9A286, 0xA38FA8, 0xC28F94, 0x7EA1A3]
            return values.map(hex)
        case .morandiWarm:
            let values: [UInt32] = colorScheme == .dark
                ? [0xD4AA92, 0x9EB3A1, 0x92A8BD, 0xCFA0A6, 0xD4C496, 0xB5A4BA]
                : [0xC69B82, 0x8EA391, 0x7E93A8, 0xBF8F95, 0xC7B685, 0xA492A8]
            return values.map(hex)
        case .morandiNordic:
            let values: [UInt32] = colorScheme == .dark
                ? [0x85A1BA, 0x90B5B3, 0xB0A2BC, 0x9FB5A1, 0xC7BAAB, 0xCCA6AC]
                : [0x6F8AA3, 0x7BA09E, 0x9D8FA8, 0x8EA390, 0xB5A899, 0xBA949A]
            return values.map(hex)
        case .systemVibrant:
            return [.blue, .green, .orange, .purple, .pink, .teal]
        }
    }

    static func kpiTokens(preset: ChartPalettePreset = .morandiClassic, colorScheme: ColorScheme) -> Color {
        preset == .systemVibrant ? .blue : chartSeries(preset: preset, colorScheme: colorScheme)[0]
    }

    static func kpiCache(preset: ChartPalettePreset = .morandiClassic, colorScheme: ColorScheme) -> Color {
        preset == .systemVibrant ? .teal : chartSeries(preset: preset, colorScheme: colorScheme)[5]
    }

    static func kpiCalls(preset: ChartPalettePreset = .morandiClassic, colorScheme: ColorScheme) -> Color {
        preset == .systemVibrant ? .indigo : chartSeries(preset: preset, colorScheme: colorScheme)[3]
    }

    static func kpiCost(preset: ChartPalettePreset = .morandiClassic, colorScheme: ColorScheme) -> Color {
        preset == .systemVibrant ? .green : chartSeries(preset: preset, colorScheme: colorScheme)[1]
    }

    static func contextBreakdownColors(
        preset: ChartPalettePreset = .morandiClassic,
        colorScheme: ColorScheme
    ) -> [Color] {
        switch preset {
        case .morandiClassic:
            let values: [UInt32] = colorScheme == .dark
                ? [0x8AA3BC, 0x9CB39E, 0xD4B096, 0xB5A2BA, 0xD1A1A6, 0x91B3B5, 0xC9B88C, 0x9CA6B8, 0xB59B92, 0x8F9BA0]
                : [0x748DA6, 0x8CA38E, 0xC9A286, 0xA38FA8, 0xC28F94, 0x7EA1A3, 0xB5A375, 0x848FA3, 0xA1867D, 0x7A868B]
            return values.map(hex)
        case .morandiWarm:
            let values: [UInt32] = colorScheme == .dark
                ? [0xD4AA92, 0x9EB3A1, 0x92A8BD, 0xCFA0A6, 0xD4C496, 0xB5A4BA, 0xC7B09B, 0x9CB4B3, 0xCB9F8D, 0xAEA7A1]
                : [0xC69B82, 0x8EA391, 0x7E93A8, 0xBF8F95, 0xC7B685, 0xA492A8, 0xB39B86, 0x89A1A0, 0xB88C7A, 0x9A938D]
            return values.map(hex)
        case .morandiNordic:
            let values: [UInt32] = colorScheme == .dark
                ? [0x85A1BA, 0x90B5B3, 0xB0A2BC, 0x9FB5A1, 0xC7BAAB, 0xCCA6AC, 0x93ACC0, 0xA2B2BD, 0xB2BCB2, 0x9FA4AE]
                : [0x6F8AA3, 0x7BA09E, 0x9D8FA8, 0x8EA390, 0xB5A899, 0xBA949A, 0x7C95A8, 0x8D9DA8, 0x9EA89E, 0x8A8F99]
            return values.map(hex)
        case .systemVibrant:
            return [.blue, .green, .orange, .purple, .pink, .teal, .yellow, .indigo, .red, .gray]
        }
    }

    static func previewSwatches(preset: ChartPalettePreset, colorScheme: ColorScheme) -> [Color] {
        if preset == .systemVibrant {
            return [.green, .blue, .orange, .purple, .teal]
        }
        let series = chartSeries(preset: preset, colorScheme: colorScheme)
        return [
            heatmapColor(level: 3, preset: preset, colorScheme: colorScheme),
            series[0],
            series[1],
            series[2],
            series[3]
        ]
    }
}

struct PilotSubtleButtonStyle: ButtonStyle {
    enum Size {
        case compact
        case regular
        case icon
    }

    var size: Size = .compact
    var tint: Color? = nil
    var isActive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        PilotSubtleButtonBody(
            configuration: configuration,
            size: size,
            tint: tint,
            isActive: isActive
        )
    }
}

private struct PilotSubtleButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let size: PilotSubtleButtonStyle.Size
    let tint: Color?
    let isActive: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    private var cornerRadius: CGFloat {
        switch size {
        case .compact, .icon:
            return 6
        case .regular:
            return 7
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return tint ?? Color.accentColor
        }
        if let tint {
            return tint
        }
        return isHovering ? .primary : .secondary
    }

    private var fillColor: Color {
        let isDark = colorScheme == .dark
        let isPressed = configuration.isPressed
        if isActive || tint != nil {
            let baseTint = tint ?? Color.accentColor
            return baseTint.opacity(isPressed ? 0.22 : (isHovering ? 0.17 : 0.12))
        }
        return Color.primary.opacity(
            isPressed ? (isDark ? 0.16 : 0.11)
                : (isHovering ? (isDark ? 0.12 : 0.085) : (isDark ? 0.075 : 0.05))
        )
    }

    private var strokeColor: Color {
        let isDark = colorScheme == .dark
        if isActive || tint != nil {
            let baseTint = tint ?? Color.accentColor
            return baseTint.opacity(isHovering ? 0.42 : 0.28)
        }
        return Color.primary.opacity(
            isHovering ? (isDark ? 0.20 : 0.14) : (isDark ? 0.12 : 0.085)
        )
    }

    var body: some View {
        sizedLabel
            .foregroundStyle(foregroundColor)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.48)
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onHover { hovering in
                isHovering = hovering
            }
    }

    @ViewBuilder
    private var sizedLabel: some View {
        switch size {
        case .compact:
            configuration.label
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
        case .regular:
            configuration.label
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
        case .icon:
            configuration.label
                .frame(width: 24, height: 22)
        }
    }
}

private final class FlippedHoverAnchorNSView: NSView {
    override var isFlipped: Bool { true }
}

struct PilotHoverPopoverAnchor<PopoverContent: View>: NSViewRepresentable {
    let isPresented: Bool
    @ViewBuilder let content: () -> PopoverContent

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = FlippedHoverAnchorNSView(frame: .zero)
        view.wantsLayer = false
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let popover = context.coordinator.popover
        if let hostingController = context.coordinator.hostingController {
            hostingController.rootView = content()
        }

        if isPresented {
            if context.coordinator.hostingController == nil {
                let hc = NSHostingController(rootView: content())
                context.coordinator.hostingController = hc
                popover.contentViewController = hc
                popover.behavior = .applicationDefined
                popover.animates = true
            }
            if !popover.isShown, nsView.window != nil {
                popover.show(relativeTo: nsView.bounds, of: nsView, preferredEdge: .maxY)
            }
        } else if popover.isShown {
            popover.close()
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if coordinator.popover.isShown {
            coordinator.popover.close()
        }
        coordinator.hostingController = nil
    }

    final class Coordinator {
        let popover = NSPopover()
        var hostingController: NSHostingController<PopoverContent>?
    }
}

struct PilotPrivacyToggleButton: View {
    enum Scope {
        case monitor
        case usage
        case accounts
    }

    let scope: Scope
    let isPrivacyMasked: Bool
    let onToggle: () -> Void

    @Environment(\.appLanguage) private var lang
    @State private var showHoverPopover = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        Button(action: onToggle) {
            Image(systemName: isPrivacyMasked ? "eye.slash.fill" : "eye")
                .font(.system(size: 11.5, weight: .medium))
        }
        .buttonStyle(
            PilotSubtleButtonStyle(
                size: .icon,
                tint: isPrivacyMasked ? .accentColor : nil,
                isActive: isPrivacyMasked
            )
        )
        .onHover { hovering in
            hoverTask?.cancel()
            hoverTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: hovering ? 200_000_000 : 120_000_000)
                guard !Task.isCancelled else { return }
                showHoverPopover = hovering
            }
        }
        .onDisappear {
            hoverTask?.cancel()
            hoverTask = nil
            showHoverPopover = false
        }
        .overlay(
            PilotHoverPopoverAnchor(isPresented: showHoverPopover) {
                popoverBody
            }
            .allowsHitTesting(false)
        )
    }

    private var popoverBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: isPrivacyMasked ? "eye.slash.fill" : "eye")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPrivacyMasked ? Color.accentColor : Color.secondary)
                Text(L10n.t(
                    zhHans: "隐私脱敏",
                    zhHant: "隱私遮罩",
                    en: "Privacy Mask",
                    ru: "Приватность",
                    lang
                ))
                .font(.callout.weight(.semibold))

                Spacer(minLength: 6)

                Text(
                    isPrivacyMasked
                        ? L10n.t(zhHans: "已开启", zhHant: "已開啟", en: "On", ru: "Вкл.", lang)
                        : L10n.t(zhHans: "未开启", zhHant: "未開啟", en: "Off", ru: "Выкл.", lang)
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isPrivacyMasked ? Color.accentColor : Color.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill((isPrivacyMasked ? Color.accentColor : Color.secondary).opacity(0.13))
                )
            }

            Text(scopeDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text(L10n.t(
                zhHans: "点击切换",
                zhHant: "點擊切換",
                en: "Click to toggle",
                ru: "Нажмите для переключения",
                lang
            ))
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
        .padding(11)
        .frame(width: 248, alignment: .leading)
        .fixedSize()
    }

    private var scopeDescription: String {
        switch scope {
        case .monitor:
            return L10n.t(
                zhHans: "开启后自动隐藏账号邮箱、当前会话标题与工作区名称，并同步至用量页、菜单栏与通知，适合截图或录屏。",
                zhHant: "開啟後自動隱藏帳號信箱、目前工作階段標題與工作區名稱，並同步至用量頁、選單列與通知，適合截圖或錄影。",
                en: "Masks account email, session titles, and workspaces across Usage, the menu bar, and notifications for screenshots.",
                ru: "Скрывает email, названия сессий и проектов на экране использования, в меню и уведомлениях — удобно для скриншотов.",
                lang
            )
        case .usage:
            return L10n.t(
                zhHans: "开启后自动隐藏「按项目」的工作区名称与「按会话」的会话标题，并同步至实时监控与菜单栏，适合截图分享账单。",
                zhHant: "開啟後自動隱藏「按專案」的工作區名稱與「按工作階段」的標題，並同步至即時監控與選單列，適合截圖分享帳單。",
                en: "Masks workspace names in By Project and session titles in By Session, synced to Live Monitor and the menu bar.",
                ru: "Скрывает названия проектов и сессий во вкладках «Проекты» и «Сессии», синхронно с монитором и меню.",
                lang
            )
        case .accounts:
            return L10n.t(
                zhHans: "开启后自动隐藏账号列表、删除弹窗、状态横幅与切换日志中的邮箱地址，并同步至实时监控、用量页与菜单栏，适合截图分享。",
                zhHant: "開啟後自動隱藏帳號列表、刪除彈窗、狀態橫幅與切換日誌中的信箱地址，並同步至即時監控、用量頁與選單列，適合截圖分享。",
                en: "Masks email addresses across the account list, alerts, banners, and activity logs, synced with Live Monitor, Usage, and the menu bar.",
                ru: "Скрывает email в списке аккаунтов, уведомлениях и журнале, синхронно с монитором, использованием и меню.",
                lang
            )
        }
    }
}
