// For looking at the menus, the beach map and the welcome without opening them: each is drawn off screen into a PNG, in
// light and dark. The rows are the menu's own items (their pictures, symbols, checkmarks and titles) laid
// out like a menu; the menu's frame, background and highlight are AppKit's and only approximated here.
// Turned on with `defaults write app.windward.wallpaper debugRender /some/folder` (see AppDelegate).

import Cocoa

@MainActor
enum DebugRender {
    static func all(menu: NSMenu, coast: NSMenu?, welcome: () -> NSView, map: () -> NSView, into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            guard let appearance = NSAppearance(named: look) else { continue }
            save(rows(menu), appearance: appearance, to: "\(dir)/menu-\(name).png")
            if let coast { save(rows(coast), appearance: appearance, to: "\(dir)/coast-\(name).png") }
            save(welcome(), appearance: appearance, to: "\(dir)/welcome-\(name).png")
            save(map(), appearance: appearance, to: "\(dir)/map-\(name).png")
        }
        NSLog("Windward: drew the menus and the welcome into %@", dir)
    }

    /// A menu's items, one row each: checkmark column, picture or symbol, title, and a chevron for a submenu.
    private static func rows(_ menu: NSMenu) -> NSView {
        var views: [NSView] = []
        for item in menu.items {
            if item.isSeparatorItem {
                let line = NSBox()
                line.boxType = .separator
                views.append(line)
                continue
            }
            if let own = item.view {
                item.view = nil // a view has one parent; this menu is only drawn, never shown
                views.append(own)
                continue
            }
            var header = false
            if #available(macOS 14, *) { header = item.isSectionHeader }
            let mark = NSTextField(labelWithString: item.state == .on ? "✓" : item.state == .mixed ? "–" : "")
            mark.widthAnchor.constraint(equalToConstant: 14).isActive = true
            var cells: [NSView] = [mark]
            if let image = item.image {
                let iv = NSImageView(image: image)
                iv.imageScaling = .scaleNone
                cells.append(iv)
            }
            let title: NSTextField
            if header {
                title = NSTextField(labelWithString: item.title)
                title.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
                title.textColor = .secondaryLabelColor
            } else if let attributed = item.attributedTitle {
                title = NSTextField(labelWithAttributedString: attributed)
            } else {
                title = NSTextField(labelWithString: item.title)
                title.font = .menuFont(ofSize: 0)
                if !item.isEnabled { title.textColor = .disabledControlTextColor }
            }
            cells.append(title)
            if item.submenu != nil {
                let spacer = NSView()
                spacer.setContentHuggingPriority(.init(1), for: .horizontal)
                cells.append(spacer)
                cells.append(NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) ?? NSImage()))
            }
            let row = NSStackView(views: cells)
            row.spacing = 6
            row.alignment = .centerY
            views.append(row)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 14)
        for v in views where v is NSBox || v is NSStackView {
            v.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -14).isActive = true
        }
        return stack
    }

    /// Lay `content` out in a window that's never shown, on the menu's background colour, and save it.
    private static func save(_ content: NSView, appearance: NSAppearance, to path: String) {
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        let background = NSView()
        background.wantsLayer = true
        appearance.performAsCurrentDrawingAppearance {
            background.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: background.topAnchor),
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        window.contentView = background
        background.layoutSubtreeIfNeeded()
        window.setContentSize(background.fittingSize)
        background.layoutSubtreeIfNeeded()
        guard let rep = background.bitmapImageRepForCachingDisplay(in: background.bounds) else { return }
        background.cacheDisplay(in: background.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
