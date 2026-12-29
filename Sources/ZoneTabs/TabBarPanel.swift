import AppKit

/// 탭 바 하나에 그릴 내용. 바뀌지 않았으면 다시 그리지 않으려고 Equatable로 둔다.
struct TabBarState: Equatable {
    struct Tab: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let label: String
    }
    var tabs: [Tab]
    var activeID: CGWindowID
    /// 고르는 중일 때, 확정하면 전환될 창. 고르는 중이 아니면 nil.
    var pendingID: CGWindowID?
    /// 바의 위치와 크기(Cocoa 좌표계).
    var frame: CGRect
    /// true면 아이콘을 가로로, false면 세로로 늘어놓는다.
    var horizontal: Bool
    /// 바를 끌어서 옮길 수 있는 범위. 가로형이면 frame.origin.x, 세로형이면 frame.origin.y가 움직일 수 있는 최소·최대값이다.
    var slideMin: CGFloat
    var slideMax: CGFloat
    /// 이 번호의 탭 뒤에 구분선을 넣는다(영역별로 묶어 보여 줄 때).
    var separators: [Int] = []
    /// 바 아래쪽에 적을 한 줄 설명(가로형에서만 쓴다). 예: 선택된 창의 이름.
    var caption: String?
    /// 탭을 몇 줄(세로형이면 몇 열)로 나눠 놓을지. 바가 창보다 길어질 때 접어서 쓴다.
    var lines: Int = 1
}

private enum Metrics {
    /// 아이콘 한 변의 길이. 나머지 치수는 모두 여기에 비례한다.
    static var iconSize: CGFloat = 24
    static var cell: CGFloat { round(iconSize * 1.5) }
    static var padding: CGFloat { max(3, round(iconSize * 0.2)) }
    static var gap: CGFloat { max(2, round(iconSize * 0.12)) }
    static var cellRadius: CGFloat { round(iconSize * 0.38) }
    static var barRadius: CGFloat { round(iconSize * 0.58) }
    /// 설정 버튼이 바의 진행 방향으로 차지하는 길이.
    static var gearLength: CGFloat { max(16, round(iconSize * 0.9)) }
    static var gearIcon: CGFloat { max(11, round(iconSize * 0.55)) }
    /// 구분선이 바의 진행 방향으로 차지하는 길이.
    static var separatorLength: CGFloat { max(9, round(iconSize * 0.4)) }
    static var captionFont: NSFont { NSFont.systemFont(ofSize: max(11, round(iconSize * 0.42)), weight: .medium) }
    static var captionHeight: CGFloat { ceil(captionFont.ascender - captionFont.descender) + 8 }
}

/// 바 안의 버튼 하나(앱 아이콘 또는 설정 버튼). 클릭과 끌기를 구분해서 알려 준다.
final class TabItemView: NSView {
    var onClick: (() -> Void)?
    var onDragBegan: (() -> Void)?
    /// 끌기 시작 지점으로부터의 이동량(화면 좌표).
    var onDragMoved: ((CGFloat, CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?

    private var pressLocation = NSPoint.zero
    private var dragging = false

    init(frame: CGRect, icon: NSImage?, iconSize: CGFloat, tint: NSColor?, title: String, active: Bool,
         pending: Bool = false) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Metrics.cellRadius
        layer?.backgroundColor = active ? NSColor.white.withAlphaComponent(0.28).cgColor : NSColor.clear.cgColor
        if pending {
            // 고르는 중인 칸은 테두리로 표시해서, 지금 앞에 있는 창(배경만 밝은 칸)과 구분한다.
            layer?.borderWidth = max(2, round(Metrics.iconSize * 0.1))
            layer?.borderColor = NSColor.white.cgColor
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.45).cgColor
        }
        toolTip = title

        let iconView = NSImageView(frame: CGRect(x: (frame.width - iconSize) / 2, y: (frame.height - iconSize) / 2,
                                                 width: iconSize, height: iconSize))
        iconView.image = icon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        if let tint = tint { iconView.contentTintColor = tint }
        addSubview(iconView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // 아이콘이 클릭을 가져가지 않게 버튼 전체가 직접 받는다.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        pressLocation = NSEvent.mouseLocation
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x - pressLocation.x
        let dy = now.y - pressLocation.y
        if !dragging {
            // 클릭하다 살짝 흔들린 것은 끌기로 보지 않는다.
            guard hypot(dx, dy) > 4 else { return }
            dragging = true
            onDragBegan?()
        }
        onDragMoved?(dx, dy)
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            dragging = false
            onDragEnded?()
        } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
    }
}

/// 마우스가 올라왔는지 알려 주는 배경 뷰.
final class HoverBackgroundView: NSVisualEffectView {
    var onHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea = hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// 영역 가장자리에 떠 있는 플로팅 바. 평소에는 반투명하고 마우스를 올리면 선명해진다.
/// 클릭해도 ZoneTabs 자체가 활성화되지 않는 패널이다.
final class TabBarPanel: NSPanel {
    var onSelect: ((CGWindowID) -> Void)?
    /// 설정 버튼을 눌렀을 때. 인자는 메뉴를 띄울 기준 뷰.
    var onSettings: ((NSView) -> Void)?
    /// 바를 끌어서 옮겼을 때. 인자는 가장자리를 따라 0(왼쪽/위)~1(오른쪽/아래) 사이의 위치.
    var onSlide: ((CGFloat) -> Void)?
    /// 마우스가 올라와 있지 않을 때의 불투명도(0~1).
    var idleOpacity: CGFloat = 0.35 { didSet { updateAlpha(animated: false) } }

    private var current: TabBarState?
    private var hovering = false
    private var dragOrigin: NSPoint?
    private var flashToken = 0
    private var flashing = false
    private let background = HoverBackgroundView()

    /// 아이콘 크기(pt). 바꾸면 다음에 그릴 때부터 적용된다.
    static var iconSize: CGFloat {
        get { Metrics.iconSize }
        set { Metrics.iconSize = newValue }
    }

    /// 한 줄에 들어가는 탭 수.
    static func perLine(tabCount: Int, lines: Int) -> Int {
        max(1, Int((Double(tabCount) / Double(max(1, lines))).rounded(.up)))
    }

    /// 길이 limit 안에 들어가려면 몇 줄로 접어야 하는지. 최대 줄 수로도 안 들어가면 최대 줄 수를 돌려준다.
    static func linesNeeded(tabCount: Int, horizontal: Bool, limit: CGFloat, maxLines: Int = 4) -> Int {
        for lines in 1...maxLines {
            let size = TabBarPanel.size(tabCount: tabCount, horizontal: horizontal, lines: lines)
            if (horizontal ? size.width : size.height) <= limit { return lines }
        }
        return maxLines
    }

    static func size(tabCount: Int, horizontal: Bool, separators: Int = 0, caption: Bool = false,
                     lines: Int = 1) -> CGSize {
        let lineCount = CGFloat(max(1, lines))
        let count = CGFloat(lines > 1 ? perLine(tabCount: tabCount, lines: lines) : tabCount)
        let short = Metrics.cell * lineCount + Metrics.gap * (lineCount - 1) + Metrics.padding * 2
        let long = Metrics.cell * count + Metrics.gap * count + Metrics.gearLength + Metrics.padding * 2
            + (Metrics.separatorLength + Metrics.gap) * CGFloat(separators)
        if horizontal {
            return CGSize(width: long, height: short + (caption ? Metrics.captionHeight : 0))
        }
        return CGSize(width: short, height: long)
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        allowsToolTipsWhenApplicationIsInactive = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.onHover = { [weak self] inside in
            self?.hovering = inside
            self?.updateAlpha(animated: true)
        }
        contentView = background
        alphaValue = idleOpacity
    }

    /// 모서리만 고정하고 가운데를 늘려 쓰는 둥근 사각형 마스크.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private func updateAlpha(animated: Bool) {
        let selecting = current?.pendingID != nil
        let target: CGFloat = (hovering || flashing || selecting || dragOrigin != nil) ? 1 : idleOpacity
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                animator().alphaValue = target
            }
        } else {
            alphaValue = target
        }
    }

    /// 단축키나 노브로 전환했을 때, 지금 어느 창이 선택됐는지 보이도록 잠깐 선명하게 한다.
    func flash() {
        flashToken += 1
        let token = flashToken
        flashing = true
        updateAlpha(animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self, self.flashToken == token else { return }
            self.flashing = false
            self.updateAlpha(animated: true)
        }
    }

    func hide() {
        current = nil
        hovering = false
        dragOrigin = nil
        orderOut(nil)
    }

    // MARK: - 끌어서 옮기기

    private func dragBegan() {
        dragOrigin = frame.origin
        updateAlpha(animated: false)
    }

    private func dragMoved(dx: CGFloat, dy: CGFloat) {
        guard let start = dragOrigin, let state = current else { return }
        var origin = start
        // 붙어 있는 가장자리를 따라서만 움직인다.
        if state.horizontal {
            origin.x = min(max(start.x + dx, state.slideMin), state.slideMax)
        } else {
            origin.y = min(max(start.y + dy, state.slideMin), state.slideMax)
        }
        setFrameOrigin(origin)
    }

    private func dragEnded() {
        guard dragOrigin != nil, let state = current else { return }
        dragOrigin = nil
        let span = state.slideMax - state.slideMin
        if span > 1 {
            // Cocoa 좌표는 아래가 0이므로 세로형은 뒤집어서 "위가 0"이 되게 한다.
            let position = state.horizontal
                ? (frame.origin.x - state.slideMin) / span
                : 1 - (frame.origin.y - state.slideMin) / span
            onSlide?(min(max(position, 0), 1))
        }
        hovering = frame.contains(NSEvent.mouseLocation)
        updateAlpha(animated: true)
    }

    private func attachDrag(to item: TabItemView) {
        item.onDragBegan = { [weak self] in self?.dragBegan() }
        item.onDragMoved = { [weak self] dx, dy in self?.dragMoved(dx: dx, dy: dy) }
        item.onDragEnded = { [weak self] in self?.dragEnded() }
    }

    // MARK: - 그리기

    func apply(_ newState: TabBarState) {
        // 끄는 도중에 다시 그리면 잡고 있던 버튼이 사라지므로 끝날 때까지 미룬다.
        if dragOrigin != nil { return }
        if newState == current, isVisible { return }
        let wasVisible = isVisible
        current = newState

        setFrame(newState.frame, display: false)
        // 레이어의 cornerRadius로는 창 뒤 흐림 효과와 그림자가 잘리지 않아 네모난 배경이 비친다.
        // 흐림 효과 자체를 둥근 모양으로 잘라내고, 그림자도 그 모양에 맞춰 다시 계산하게 한다.
        background.maskImage = TabBarPanel.roundedMask(radius: Metrics.barRadius)

        background.subviews.forEach { $0.removeFromSuperview() }
        // 가로형은 왼쪽부터, 세로형은 위부터 배치한다(Cocoa 좌표는 아래가 0이라 위에서 내려간다).
        // 가로형에서 설명 줄이 있으면 그만큼 위로 올려 배치하고, 바가 내용보다 넓으면 가운데로 모은다.
        let captionSpace = (newState.horizontal && newState.caption != nil) ? Metrics.captionHeight : 0
        let content = TabBarPanel.size(tabCount: newState.tabs.count, horizontal: newState.horizontal,
                                       separators: newState.separators.count, lines: newState.lines)
        let lines = max(1, newState.lines)
        let perLine = TabBarPanel.perLine(tabCount: newState.tabs.count, lines: lines)
        let across = (Metrics.cell + Metrics.gap) * CGFloat(lines - 1)
        var x = newState.horizontal ? max(Metrics.padding, (newState.frame.width - content.width) / 2 + Metrics.padding)
                                    : Metrics.padding
        // 여러 줄이면 가로형은 맨 윗줄부터, 세로형은 맨 왼쪽 열부터 채운다.
        var y = newState.horizontal ? Metrics.padding + captionSpace + across
                                    : newState.frame.height - Metrics.padding - Metrics.cell
        let startX = x, startY = y
        for (index, tab) in newState.tabs.enumerated() {
            let icon = NSRunningApplication(processIdentifier: tab.pid)?.icon
            let item = TabItemView(
                frame: CGRect(x: x, y: y, width: Metrics.cell, height: Metrics.cell),
                icon: icon, iconSize: Metrics.iconSize, tint: nil,
                title: tab.label, active: tab.id == newState.activeID,
                pending: tab.id == newState.pendingID)
            let id = tab.id
            item.onClick = { [weak self] in self?.onSelect?(id) }
            attachDrag(to: item)
            background.addSubview(item)
            if newState.horizontal {
                x += Metrics.cell + Metrics.gap
            } else {
                y -= Metrics.cell + Metrics.gap
            }
            // 한 줄이 다 찼으면 다음 줄로 넘어간다.
            if lines > 1, (index + 1) % perLine == 0, index + 1 < newState.tabs.count {
                if newState.horizontal {
                    x = startX
                    y -= Metrics.cell + Metrics.gap
                } else {
                    y = startY
                    x += Metrics.cell + Metrics.gap
                }
            }

            // 묶음 사이의 구분선.
            if newState.separators.contains(index) {
                let line = NSView()
                line.wantsLayer = true
                line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.35).cgColor
                line.layer?.cornerRadius = 1
                let length = round(Metrics.cell * 0.6)
                if newState.horizontal {
                    line.frame = CGRect(x: x + Metrics.separatorLength / 2 - 1, y: y + (Metrics.cell - length) / 2,
                                        width: 2, height: length)
                    x += Metrics.separatorLength + Metrics.gap
                } else {
                    let top = y + Metrics.cell
                    line.frame = CGRect(x: Metrics.padding + (Metrics.cell - length) / 2,
                                        y: top - Metrics.separatorLength / 2 - 1, width: length, height: 2)
                    y -= Metrics.separatorLength + Metrics.gap
                }
                background.addSubview(line)
            }
        }

        if captionSpace > 0, let caption = newState.caption {
            let label = NSTextField(labelWithString: caption)
            label.font = Metrics.captionFont
            label.textColor = .white
            label.alignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.frame = CGRect(x: Metrics.padding * 2, y: Metrics.padding,
                                 width: newState.frame.width - Metrics.padding * 4, height: captionSpace - 4)
            background.addSubview(label)
        }

        // 맨 끝의 설정 버튼.
        // 여러 줄일 때는 줄 전체 높이(폭)를 차지하게 해서 맨 끝에 둔다.
        let gearFrame = newState.horizontal
            ? CGRect(x: startX + (Metrics.cell + Metrics.gap) * CGFloat(lines > 1 ? perLine : newState.tabs.count)
                        + (Metrics.separatorLength + Metrics.gap) * CGFloat(newState.separators.count),
                     y: Metrics.padding + captionSpace, width: Metrics.gearLength, height: Metrics.cell + across)
            : CGRect(x: Metrics.padding, y: Metrics.padding, width: Metrics.cell + across, height: Metrics.gearLength)
        let gearImage = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: "설정")
        let gear = TabItemView(frame: gearFrame, icon: gearImage, iconSize: Metrics.gearIcon,
                               tint: NSColor.white.withAlphaComponent(0.75),
                               title: "설정 (끌어서 바 옮기기)", active: false)
        gear.onClick = { [weak self, weak gear] in
            guard let self = self, let gear = gear else { return }
            self.onSettings?(gear)
        }
        attachDrag(to: gear)
        background.addSubview(gear)

        // 고르는 중에는 선명하게, 끝나면 원래대로.
        updateAlpha(animated: wasVisible)
        if !wasVisible {
            // 새로 나타날 때는 마우스 위치를 직접 확인해 호버 상태를 맞춘다.
            hovering = newState.frame.contains(NSEvent.mouseLocation)
            updateAlpha(animated: false)
        }
        display()
        invalidateShadow()
        orderFrontRegardless()
    }
}
