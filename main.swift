import Cocoa

let headerH: CGFloat = 30
let fm = FileManager.default
/// `--sandbox <dir>` runs against a throwaway notes folder and settings (used for the demo recording).
let sandboxDir: URL? = CommandLine.arguments.firstIndex(of: "--sandbox").map { URL(fileURLWithPath: CommandLine.arguments[$0 + 1]) }
let support = sandboxDir ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MyNotes")
let root = support.appendingPathComponent("Notes")
let agentURL = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/local.mynotes.plist")
let ud = sandboxDir == nil ? UserDefaults.standard : UserDefaults(suiteName: "local.mynotes.sandbox")!

func same(_ a: URL, _ b: URL) -> Bool { a.standardizedFileURL.path == b.standardizedFileURL.path }
func inside(_ a: URL, _ dir: URL) -> Bool { a.standardizedFileURL.path.hasPrefix(dir.standardizedFileURL.path + "/") }
func unique(_ dir: URL, _ base: String, _ ext: String?) -> URL {
    var i = 1
    while true {
        let n = i == 1 ? base : "\(base) \(i)"
        var u = dir.appendingPathComponent(n)
        if let e = ext, !e.isEmpty { u = u.appendingPathExtension(e) }
        if !fm.fileExists(atPath: u.path) { return u }
        i += 1
    }
}

final class Node {
    let url: URL; let isDir: Bool; weak var parent: Node?
    private var cache: [Node]?
    init(_ url: URL, _ parent: Node?) {
        self.url = url; self.parent = parent
        var d: ObjCBool = false; fm.fileExists(atPath: url.path, isDirectory: &d); isDir = d.boolValue
    }
    var name: String { isDir ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent }
    var children: [Node] {
        if let c = cache { return c }
        let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let c = items.map { Node($0, self) }.sorted {
            $0.isDir != $1.isDir ? $0.isDir : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        cache = c; return c
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        super.performKeyEquivalent(with: e) || (NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false)
    }
    // The window carries a transparent margin around the shape; don't let AppKit
    // push that margin below the menu bar (which kept the pane ~44pt from the top).
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class Header: NSView {
    var onDoubleClick: (() -> Void)?
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    private var start: (mouse: NSPoint, origin: NSPoint)?
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { onDoubleClick?(); start = nil; return }
        if let w = window { start = (NSEvent.mouseLocation, w.frame.origin) }
    }
    // Manual drag (not performDrag) so the pane can reach the top of the screen.
    override func mouseDragged(with e: NSEvent) {
        guard let w = window, let s = start else { return }
        let m = NSEvent.mouseLocation
        var o = NSPoint(x: s.origin.x + m.x - s.mouse.x, y: s.origin.y + m.y - s.mouse.y)
        if let vf = (w.screen ?? NSScreen.main)?.visibleFrame {
            o.y = min(o.y, vf.maxY - w.frame.height + liquidMargin)   // pane top stops at the menu bar
        }
        w.setFrameOrigin(o)
    }
    override func mouseUp(with e: NSEvent) { start = nil }
}

/// Button that shows the pointing-hand cursor on hover, even when the panel isn't key.
final class HoverButton: NSButton {
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func cursorUpdate(with e: NSEvent) { NSCursor.pointingHand.set() }
    override func mouseEntered(with e: NSEvent) { NSCursor.pointingHand.set() }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

/// Text view that shows the I-beam on hover even before the panel is focused.
final class Editor: NSTextView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if !trackingAreas.contains(where: { $0.owner === self && $0.options.contains(.activeAlways) }) {
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        }
    }
    override func cursorUpdate(with e: NSEvent) { NSCursor.iBeam.set() }
    override func mouseEntered(with e: NSEvent) { NSCursor.iBeam.set() }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }
}

final class Divider: NSView {
    var onDrag: ((CGFloat) -> Void)?, currentWidth: (() -> CGFloat)?
    private var startX: CGFloat = 0, startW: CGFloat = 0
    override func draw(_ r: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height).fill()
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func cursorUpdate(with e: NSEvent) { NSCursor.resizeLeftRight.set() }
    override func mouseEntered(with e: NSEvent) { NSCursor.resizeLeftRight.set() }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { startX = NSEvent.mouseLocation.x; startW = currentWidth?() ?? 150 }
    override func mouseDragged(with e: NSEvent) { onDrag?(startW + NSEvent.mouseLocation.x - startX) }
}

final class Cell: NSTableCellView {
    var iconW: NSLayoutConstraint!, gap: NSLayoutConstraint!
}

final class Outline: NSOutlineView {
    var onDelete: (() -> Void)?, onRename: (() -> Void)?
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 51, 117: onDelete?()
        case 36, 76: onRename?()
        default: super.keyDown(with: e)
        }
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        let r = row(at: convert(e.locationInWindow, from: nil))
        if r < 0 { deselectAll(nil) } else if !selectedRowIndexes.contains(r) { selectRowIndexes([r], byExtendingSelection: false) }
        return super.menu(for: e)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSWindowDelegate,
                         NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
    var panel: Panel!, liquid: Liquid!, expandedView: NSView!
    var divider: Divider!, sidebarWidth: NSLayoutConstraint!, sidebar: NSScrollView!, outline: Outline!
    var textView: NSTextView!, titleLabel: NSTextField!
    var status: NSStatusItem!, loginItem: NSMenuItem!
    var rootNode = Node(root, nil)
    var current: URL?
    var collapsed: Bool { liquid.collapsed }
    var saveTimer: Timer?
    var demoBackdrop: NSWindow?

    // MARK: launch
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStorage()
        buildMainMenu()
        buildPanel()
        buildStatusItem()
        reload()
        if let p = ud.string(forKey: "current"), fm.fileExists(atPath: p) { open(URL(fileURLWithPath: p)) }
        else if let first = firstFile(rootNode) { open(first) }
        panel.orderFrontRegardless()
        if CommandLine.arguments.contains("--demo") { runDemo() }
        if CommandLine.arguments.contains("--demo-fullscreen") { runFullScreenDemo() }
    }

    func setupStorage() {
        if !fm.fileExists(atPath: root.path) {
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            let old = support.appendingPathComponent("note.txt")
            if fm.fileExists(atPath: old.path) { try? fm.moveItem(at: old, to: root.appendingPathComponent("Note.md")) }
            else { fm.createFile(atPath: root.appendingPathComponent("Note.md").path, contents: nil) }
        }
    }

    func firstFile(_ n: Node) -> URL? {
        for c in n.children { if !c.isDir { return c.url } }
        for c in n.children where c.isDir { if let f = firstFile(c) { return f } }
        return nil
    }

    func button(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = HoverButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.isBordered = false; b.contentTintColor = .secondaryLabelColor; b.toolTip = tip
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    func buildPanel() {
        let vf = NSScreen.main?.visibleFrame ?? .init(x: 0, y: 0, width: 1440, height: 900)
        var anchor = ud.string(forKey: "anchor").map(NSPointFromString)
        var size = ud.string(forKey: "paneSize").map(NSSizeFromString)
        if anchor == nil || size == nil, let old = ud.string(forKey: "frame").map(NSRectFromString) {   // migrate
            anchor = NSPoint(x: old.maxX, y: old.maxY); size = old.size
        }
        var sz = size ?? NSSize(width: 480, height: 400)
        if sz.width < minPane.width || sz.height < minPane.height { sz = NSSize(width: 480, height: 400) }
        var a = anchor ?? NSPoint(x: vf.maxX - 20, y: vf.maxY - 20)
        if !NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: a.x - 20, y: a.y - 20)) }) { a = NSPoint(x: vf.maxX - 20, y: vf.maxY - 20) }

        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.delegate = self

        liquid = Liquid(panel: panel, anchor: a, paneSize: sz, collapsed: ud.bool(forKey: "collapsed"))
        liquid.onExpanded = { [weak self] in
            guard let self else { return }
            self.panel.makeKey(); self.panel.makeFirstResponder(self.textView)
        }
        liquid.onCollapse = { [weak self] in self?.saveNote(); self?.panel.makeFirstResponder(nil) }
        expandedView = liquid.pane

        let header = Header(); header.translatesAutoresizingMaskIntoConstraints = false
        header.onDoubleClick = { [weak self] in self?.liquid.collapse() }
        expandedView.addSubview(header)
        let sideB = button("sidebar.left", "Toggle sidebar (⌃⌘S)", #selector(toggleSidebar))
        let folderB = button("folder.badge.plus", "New folder (⇧⌘N)", #selector(newFolder))
        let noteB = button("square.and.pencil", "New note (⌘N)", #selector(newNote))
        let collapseB = button("arrow.down.right.and.arrow.up.left", "Collapse (⌘M)", #selector(collapseAction))
        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium); titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle; titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        [sideB, folderB, noteB, titleLabel, collapseB].forEach { header.addSubview($0) }

        // sidebar
        outline = Outline()
        let col = NSTableColumn(identifier: .init("name")); col.resizingMask = .autoresizingMask
        outline.addTableColumn(col); outline.outlineTableColumn = col
        outline.headerView = nil
        outline.style = .sourceList
        outline.backgroundColor = .clear
        outline.rowSizeStyle = .small
        outline.indentationPerLevel = 12
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outline.dataSource = self; outline.delegate = self
        outline.target = self; outline.doubleAction = #selector(outlineDoubleClick)
        outline.registerForDraggedTypes([.fileURL])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        outline.onDelete = { [weak self] in self?.deleteSelected() }
        outline.onRename = { [weak self] in self?.renameSelected() }
        let m = NSMenu()
        m.addItem(withTitle: "New Note", action: #selector(newNote), keyEquivalent: "").target = self
        m.addItem(withTitle: "New Folder", action: #selector(newFolder), keyEquivalent: "").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Rename", action: #selector(renameSelected), keyEquivalent: "").target = self
        m.addItem(withTitle: "Move to Trash", action: #selector(deleteSelected), keyEquivalent: "").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Reveal in Finder", action: #selector(revealInFinder), keyEquivalent: "").target = self
        outline.menu = m
        sidebar = NSScrollView(); sidebar.documentView = outline
        sidebar.drawsBackground = false; sidebar.hasVerticalScroller = true; sidebar.autohidesScrollers = true

        // editor
        let editor = NSScrollView()
        editor.drawsBackground = false; editor.hasVerticalScroller = true; editor.autohidesScrollers = true
        let tv = Editor(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true; tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)
        editor.documentView = tv
        textView = tv
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 13 * zoom)
        textView.textColor = .labelColor; textView.insertionPointColor = .labelColor
        textView.isRichText = false; textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false; textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 6)
        textView.delegate = self

        sidebar.translatesAutoresizingMaskIntoConstraints = false
        editor.translatesAutoresizingMaskIntoConstraints = false
        divider = Divider(); divider.translatesAutoresizingMaskIntoConstraints = false
        divider.onDrag = { [weak self] w in self?.setSidebarWidth(w, save: true) }
        divider.currentWidth = { [weak self] in self?.sidebarWidth.constant ?? 150 }
        expandedView.addSubview(sidebar); expandedView.addSubview(editor); expandedView.addSubview(divider)
        sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: 150)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: expandedView.topAnchor),
            header.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: headerH),
            sideB.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            folderB.leadingAnchor.constraint(equalTo: sideB.trailingAnchor, constant: 10),
            noteB.leadingAnchor.constraint(equalTo: folderB.trailingAnchor, constant: 10),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: noteB.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: collapseB.leadingAnchor, constant: -8),
            titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor).withPriority(.defaultLow),
            collapseB.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            sideB.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            folderB.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            noteB.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            collapseB.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            sidebarWidth,
            sidebar.topAnchor.constraint(equalTo: header.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
            sidebar.bottomAnchor.constraint(equalTo: expandedView.bottomAnchor, constant: -4),
            editor.topAnchor.constraint(equalTo: header.bottomAnchor),
            editor.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            editor.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
            editor.bottomAnchor.constraint(equalTo: expandedView.bottomAnchor, constant: -4),
            editor.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).withPriority(.defaultHigh),
            divider.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            divider.bottomAnchor.constraint(equalTo: expandedView.bottomAnchor, constant: -8),
            divider.centerXAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.widthAnchor.constraint(equalToConstant: 8),
        ])
        expandedView.layoutSubtreeIfNeeded()
        applySidebar(hidden: ud.bool(forKey: "sidebarHidden"))
    }

    func buildMainMenu() {
        let main = NSMenu()
        func sub(_ title: String) -> NSMenu { let i = NSMenuItem(); main.addItem(i); let m = NSMenu(title: title); i.submenu = m; return m }
        let app = sub("MyNotes")
        app.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = sub("File")
        file.addItem(withTitle: "New Note", action: #selector(newNote), keyEquivalent: "n").target = self
        let nf = file.addItem(withTitle: "New Folder", action: #selector(newFolder), keyEquivalent: "n")
        nf.keyEquivalentModifierMask = [.command, .shift]; nf.target = self
        let sb = file.addItem(withTitle: "Toggle Sidebar", action: #selector(toggleSidebar), keyEquivalent: "s")
        sb.keyEquivalentModifierMask = [.command, .control]; sb.target = self
        file.addItem(withTitle: "Shrink to Bubble", action: #selector(collapseAction), keyEquivalent: "m").target = self
        let e = sub("Edit")
        e.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        e.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
        e.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        e.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        e.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        e.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        e.addItem(withTitle: "Find", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f").tag = 1
        let v = sub("View")
        v.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "=").target = self
        let plus = v.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        plus.target = self; plus.isHidden = true; plus.allowsKeyEquivalentWhenHidden = true
        v.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-").target = self
        v.addItem(withTitle: "Actual Size", action: #selector(zoomReset), keyEquivalent: "0").target = self
        NSApp.mainMenu = main
    }

    // MARK: zoom (editor text size, remembered)
    var zoom: CGFloat {
        get { let z = ud.double(forKey: "zoom"); return z > 0 ? CGFloat(z) : 1 }
        set { ud.set(Double(min(3, max(0.5, newValue))), forKey: "zoom"); textView.font = .systemFont(ofSize: 13 * zoom) }
    }
    @objc func zoomIn() { zoom = (zoom * 10 + 1).rounded() / 10 }
    @objc func zoomOut() { zoom = (zoom * 10 - 1).rounded() / 10 }
    @objc func zoomReset() { zoom = 1 }

    func buildStatusItem() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let tpl = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in
            var s = BlobState(); s.jiggleT = -100
            let p = NSBezierPath(cgPath: smoothPath(blobOutline(center: CGPoint(x: r.midX, y: r.midY), t: 2.1, s: s, base: 6.6)))
            p.lineWidth = 1.5; NSColor.black.setStroke(); p.stroke(); return true
        }
        tpl.isTemplate = true
        status.button?.image = tpl
        let m = NSMenu()
        m.addItem(withTitle: "Show / Hide", action: #selector(toggleVisible), keyEquivalent: "").target = self
        m.addItem(withTitle: "Bubble / Expand", action: #selector(toggleCollapse), keyEquivalent: "").target = self
        m.addItem(withTitle: "Open Notes Folder", action: #selector(openRoot), keyEquivalent: "").target = self
        m.addItem(.separator())
        loginItem = m.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = fm.fileExists(atPath: agentURL.path) ? .on : .off
        m.addItem(.separator())
        m.addItem(withTitle: "Quit MyNotes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = m
    }

    // MARK: collapse
    @objc func toggleVisible() { liquid.setVisible(!panel.isVisible) }
    @objc func toggleCollapse() { collapsed ? liquid.expand() : liquid.collapse() }
    @objc func collapseAction() { liquid.collapse() }
    func windowDidMove(_ n: Notification) { liquid.windowMoved() }

    // MARK: sidebar
    @objc func toggleSidebar() {
        applySidebar(hidden: !sidebar.isHidden)
    }

    var savedSidebarWidth: CGFloat { CGFloat(ud.object(forKey: "sidebarWidth") as? Double ?? 150) }

    func applySidebar(hidden: Bool) {
        sidebar.isHidden = hidden
        divider.isHidden = hidden
        sidebarWidth.constant = hidden ? 0 : savedSidebarWidth
        ud.set(hidden, forKey: "sidebarHidden")
    }

    func setSidebarWidth(_ w: CGFloat, save: Bool) {
        let maxW = max(100, min(400, expandedView.bounds.width - 140))
        let c = min(max(w, 100), maxW)
        sidebarWidth.constant = c
        if save { ud.set(Double(c), forKey: "sidebarWidth") }
    }

    // MARK: outline data
    func outlineView(_ ov: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { ((item as? Node) ?? rootNode).children.count }
    func outlineView(_ ov: NSOutlineView, child i: Int, ofItem item: Any?) -> Any { ((item as? Node) ?? rootNode).children[i] }
    func outlineView(_ ov: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as! Node).isDir }
    func outlineView(_ ov: NSOutlineView, viewFor col: NSTableColumn?, item: Any) -> NSView? {
        let n = item as! Node
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (ov.makeView(withIdentifier: id, owner: nil) as? Cell) ?? {
            let c = Cell(); c.identifier = id
            let iv = NSImageView(); iv.translatesAutoresizingMaskIntoConstraints = false
            let tf = NSTextField(labelWithString: ""); tf.translatesAutoresizingMaskIntoConstraints = false
            tf.lineBreakMode = .byTruncatingTail; tf.font = .systemFont(ofSize: 12); tf.delegate = self
            tf.cell?.isScrollable = true
            c.addSubview(iv); c.addSubview(tf); c.imageView = iv; c.textField = tf
            c.iconW = iv.widthAnchor.constraint(equalToConstant: 14)
            c.gap = tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 5)
            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2),
                iv.centerYAnchor.constraint(equalTo: c.centerYAnchor),
                c.iconW, c.gap,
                tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -2),
                tf.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            ])
            return c
        }()
        cell.textField?.stringValue = n.name
        cell.textField?.isEditable = false
        cell.imageView?.image = n.isDir ? NSImage(systemSymbolName: "folder", accessibilityDescription: nil) : nil
        cell.iconW.constant = n.isDir ? 14 : 0
        cell.gap.constant = n.isDir ? 5 : 0
        cell.imageView?.contentTintColor = n.isDir ? .controlAccentColor : .secondaryLabelColor
        return cell
    }

    func outlineViewSelectionDidChange(_ n: Notification) {
        guard let node = outline.item(atRow: outline.selectedRow) as? Node, !node.isDir else { return }
        if current == nil || !same(node.url, current!) { open(node.url) }
    }
    func outlineViewItemDidExpand(_ n: Notification) { saveExpanded() }
    func outlineViewItemDidCollapse(_ n: Notification) { saveExpanded() }
    func saveExpanded() {
        let paths = (0..<outline.numberOfRows).compactMap { r -> String? in
            let n = outline.item(atRow: r) as! Node; return outline.isItemExpanded(n) ? n.url.path : nil
        }
        ud.set(paths, forKey: "expanded")
    }

    @objc func outlineDoubleClick() {
        guard let node = outline.item(atRow: outline.clickedRow) as? Node else { return }
        if node.isDir { outline.isItemExpanded(node) ? outline.collapseItem(node) : outline.expandItem(node) }
        else { renameSelected() }
    }

    func reload() {
        let expanded = Set(ud.stringArray(forKey: "expanded") ?? [])
        rootNode = Node(root, nil)
        outline.reloadData()
        var r = 0
        while r < outline.numberOfRows {
            if let n = outline.item(atRow: r) as? Node, n.isDir, expanded.contains(n.url.path) { outline.expandItem(n) }
            r += 1
        }
        if let c = current { select(c) }
    }

    func row(of url: URL) -> Int {
        for r in 0..<outline.numberOfRows { if let n = outline.item(atRow: r) as? Node, same(n.url, url) { return r } }
        return -1
    }

    func select(_ url: URL) {
        var chain: [URL] = []; var u = url.deletingLastPathComponent()
        while inside(u, root) { chain.insert(u, at: 0); u = u.deletingLastPathComponent() }
        for d in chain { let r = row(of: d); if r >= 0 { outline.expandItem(outline.item(atRow: r)) } }
        let r = row(of: url)
        if r >= 0 { outline.selectRowIndexes([r], byExtendingSelection: false); outline.scrollRowToVisible(r) }
    }

    var selectedNode: Node? { outline.item(atRow: outline.selectedRow) as? Node }

    var targetDir: URL {
        guard let n = selectedNode else { return root }
        return n.isDir ? n.url : n.url.deletingLastPathComponent()
    }

    // MARK: file actions
    @objc func newNote() {
        if collapsed { liquid.expand() }
        let u = unique(targetDir, "Untitled", "md")
        fm.createFile(atPath: u.path, contents: nil)
        open(u); reload(); renameSelected()
    }

    @objc func newFolder() {
        if collapsed { liquid.expand() }
        let u = unique(targetDir, "New Folder", nil)
        try? fm.createDirectory(at: u, withIntermediateDirectories: false)
        reload(); select(u); renameSelected()
    }

    @objc func renameSelected() {
        if sidebar.isHidden { toggleSidebar() }
        let r = outline.selectedRow; guard r >= 0,
              let cell = outline.view(atColumn: 0, row: r, makeIfNecessary: true) as? NSTableCellView,
              let tf = cell.textField else { return }
        tf.isEditable = true
        panel.makeKey()
        panel.makeFirstResponder(tf)
        tf.currentEditor()?.selectAll(nil)
    }

    func controlTextDidEndEditing(_ n: Notification) {
        guard let tf = n.object as? NSTextField else { return }
        tf.isEditable = false
        let r = outline.row(for: tf)
        guard r >= 0, let node = outline.item(atRow: r) as? Node else { return }
        let name = tf.stringValue.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != node.name else { tf.stringValue = node.name; focusEditorIfFile(node); return }
        var dest = node.url.deletingLastPathComponent().appendingPathComponent(name)
        if !node.isDir { dest.appendPathExtension(node.url.pathExtension.isEmpty ? "md" : node.url.pathExtension) }
        if fm.fileExists(atPath: dest.path) { NSSound.beep(); tf.stringValue = node.name; return }
        move(node.url, to: dest)
        reload(); select(dest)
        focusEditorIfFile(node)
    }

    func focusEditorIfFile(_ n: Node) { if !n.isDir { DispatchQueue.main.async { self.panel.makeFirstResponder(self.textView) } } }

    func move(_ src: URL, to dest: URL) {
        saveNote()
        guard (try? fm.moveItem(at: src, to: dest)) != nil else { NSSound.beep(); return }
        if let c = current {
            if same(c, src) { current = dest }
            else if inside(c, src) {
                current = URL(fileURLWithPath: dest.path + c.standardizedFileURL.path.dropFirst(src.standardizedFileURL.path.count))
            }
            updateTitle()
            ud.set(current?.path, forKey: "current")
        }
    }

    @objc func deleteSelected() {
        guard let n = selectedNode else { return }
        saveNote()
        try? fm.trashItem(at: n.url, resultingItemURL: nil)
        if let c = current, same(c, n.url) || inside(c, n.url) { current = nil; showFile(nil) }
        reload()
    }

    @objc func revealInFinder() {
        if let n = selectedNode { NSWorkspace.shared.activateFileViewerSelecting([n.url]) } else { openRoot() }
    }
    @objc func openRoot() { NSWorkspace.shared.open(root) }

    // MARK: drag & drop
    func outlineView(_ ov: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? { (item as! Node).url as NSURL }

    func dropDir(_ item: Any?) -> Node {
        guard let n = item as? Node else { return rootNode }
        return n.isDir ? n : (n.parent ?? rootNode)
    }

    func outlineView(_ ov: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex i: Int) -> NSDragOperation {
        let dir = dropDir(item)
        ov.setDropItem(dir === rootNode ? nil : dir, dropChildIndex: NSOutlineViewDropOnItemIndex)
        let local = (info.draggingSource as? NSOutlineView) === outline
        for u in urls(info) {
            if local && (same(u, dir.url) || inside(dir.url, u) || same(u.deletingLastPathComponent(), dir.url)) { return [] }
        }
        return local ? .move : .copy
    }

    func outlineView(_ ov: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex i: Int) -> Bool {
        let dir = dropDir(item).url
        let local = (info.draggingSource as? NSOutlineView) === outline
        var last: URL?
        for u in urls(info) {
            let d = unique(dir, u.deletingPathExtension().lastPathComponent, u.pathExtension)
            if local { move(u, to: d) } else { try? fm.copyItem(at: u, to: d) }
            last = d
        }
        reload()
        if let l = last { select(l) }
        return true
    }

    func urls(_ info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    // MARK: editor
    func open(_ url: URL) {
        saveNote()
        current = url
        showFile(url)
        ud.set(url.path, forKey: "current")
        select(url)
    }

    func showFile(_ url: URL?) {
        if let u = url, let s = try? String(contentsOf: u, encoding: .utf8) {
            textView.string = s; textView.isEditable = true
        } else {
            textView.string = ""; textView.isEditable = false
        }
        textView.undoManager?.removeAllActions()
        updateTitle()
    }

    func updateTitle() { titleLabel.stringValue = current.map { $0.deletingPathExtension().lastPathComponent } ?? "" }

    func textDidChange(_ n: Notification) {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in self?.saveNote() }
    }

    func saveNote() {
        saveTimer?.invalidate(); saveTimer = nil
        guard let u = current, textView.isEditable, fm.fileExists(atPath: u.path) else { return }
        try? textView.string.write(to: u, atomically: true, encoding: .utf8)
    }

    // MARK: login
    @objc func toggleLogin() {
        if fm.fileExists(atPath: agentURL.path) { try? fm.removeItem(at: agentURL); loginItem.state = .off }
        else { installLoginAgent(); loginItem.state = .on }
    }

    func installLoginAgent() {
        let plist: [String: Any] = ["Label": "local.mynotes",
                                    "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
                                    "RunAtLoad": true]
        try? fm.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        (plist as NSDictionary).write(to: agentURL, atomically: true)
    }

    func applicationWillTerminate(_ n: Notification) { saveNote(); liquid.persist() }
}

extension NSLayoutConstraint { func withPriority(_ p: NSLayoutConstraint.Priority) -> Self { priority = p; return self } }

// MARK: icon — pure glass tile
func squircle(_ r: NSRect) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225) }

/// Draws the glass tile. `solid` adds a frosted body for places with no live glass behind it (app icon).
func drawGlass(in rect: NSRect, solid: Bool) {
    let w = rect.width, shape = squircle(rect)
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    if solid {
        NSGradient(colors: [NSColor(white: 0.97, alpha: 0.62), NSColor(white: 0.80, alpha: 0.40), NSColor(white: 0.62, alpha: 0.38)])!
            .draw(in: rect, angle: -90)
    } else {
        NSColor(white: 1, alpha: 0.07).setFill(); rect.fill()
    }
    // specular sheen across the top
    let sheen = NSRect(x: rect.minX, y: rect.midY - w * 0.02, width: w, height: w * 0.52)
    NSGradient(colors: [NSColor(white: 1, alpha: solid ? 0.55 : 0.30), NSColor(white: 1, alpha: 0)])!.draw(in: sheen, angle: -90)
    // faint bottom bounce light
    NSGradient(colors: [NSColor(white: 1, alpha: 0), NSColor(white: 1, alpha: solid ? 0.25 : 0.12)])!
        .draw(in: NSRect(x: rect.minX, y: rect.minY, width: w, height: w * 0.25), angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    guard solid else { return }   // the floating bubble stays borderless
    // dark outer hairline: visible on light backgrounds
    let outer = squircle(rect.insetBy(dx: 0.5, dy: 0.5)); outer.lineWidth = max(1, w * 0.006)
    NSColor(white: 0, alpha: 0.30).setStroke(); outer.stroke()
    // bright inner rim: visible on dark backgrounds, strongest at the top
    let inner = squircle(rect.insetBy(dx: max(1.5, w * 0.012), dy: max(1.5, w * 0.012))); inner.lineWidth = max(1, w * 0.008)
    NSGraphicsContext.saveGraphicsState()
    let cg = NSGraphicsContext.current!.cgContext
    cg.addPath(inner.cgPath); cg.setLineWidth(inner.lineWidth); cg.replacePathWithStrokedPath(); cg.clip()
    NSGradient(colors: [NSColor(white: 1, alpha: 0.85), NSColor(white: 1, alpha: 0.28), NSColor(white: 1, alpha: 0.5)])!.draw(in: rect, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
}

func writeIconset(_ dir: String) {
    try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (base, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
        let px = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let s = CGFloat(px), inner = NSRect(x: s * 0.1, y: s * 0.1 + s * 0.01, width: s * 0.8, height: s * 0.8)
        let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
        sh.shadowBlurRadius = s * 0.02; sh.shadowOffset = NSSize(width: 0, height: -s * 0.01); sh.set()
        NSColor.black.setFill(); NSBezierPath(roundedRect: inner, xRadius: s * 0.18, yRadius: s * 0.18).fill()
        NSShadow().set()
        drawGlass(in: inner, solid: true)
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }
}

if let i = CommandLine.arguments.firstIndex(of: "--iconset") { writeIconset(CommandLine.arguments[i + 1]); exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
