// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

// The app icon, large enough to carry the name, in the middle of the screen.
// The windows stay visible around it.
struct LaunchOverlayLayout {
    static let cardSide: CGFloat = 220
    static let cardRadius: CGFloat = 50
    static let shadowMargin: CGFloat = 60

    let cardRect: CGRect
    let panelRect: CGRect

    init(bounds: CGRect) {
        let side = Self.cardSide
        cardRect = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        panelRect = cardRect.insetBy(dx: -Self.shadowMargin, dy: -Self.shadowMargin)
    }
}

@MainActor
final class LaunchOverlayPanel: NSPanel {
    let overlay: LaunchOverlayView

    init(screen: NSScreen) {
        let frame = LaunchOverlayLayout(bounds: screen.frame).panelRect
        overlay = LaunchOverlayView(
            frame: CGRect(origin: .zero, size: frame.size),
            scale: screen.backingScaleFactor
        )
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = overlay
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}

@MainActor
final class LaunchOverlayView: NSView {
    private static let markWidth: CGFloat = 150
    private static let markRaise: CGFloat = 16
    private static let name = "OmniPages"

    private let scale: CGFloat
    private let card = CALayer()
    private let strip = CALayer()
    private let title = CATextLayer()
    private(set) var columnLayers: [CALayer] = []

    init(frame: CGRect, scale: CGFloat) {
        self.scale = scale
        super.init(frame: frame)
        wantsLayer = true
        buildLayers()
        apply(progress: 0)
    }

    required init?(coder: NSCoder) {
        nil
    }

    private var unit: CGFloat {
        Self.markWidth / LaunchStrip.visibleWidth
    }

    private func buildLayers() {
        guard let host = layer else { return }
        let layout = LaunchOverlayLayout(bounds: bounds)
        card.frame = layout.cardRect
        card.backgroundColor = OmniWMBrandMark.color(OmniWMBrandMark.tileRGB)
        card.cornerRadius = LaunchOverlayLayout.cardRadius
        card.cornerCurve = .continuous
        card.shadowColor = NSColor.black.cgColor
        card.shadowOpacity = 0.35
        card.shadowRadius = 24
        card.shadowOffset = CGSize(width: 0, height: -8)
        host.addSublayer(card)

        let height = LaunchStrip.tallestColumn * unit
        strip.frame = CGRect(
            x: card.bounds.midX - Self.markWidth / 2,
            y: card.bounds.midY + Self.markRaise - height / 2,
            width: Self.markWidth,
            height: height
        )
        strip.masksToBounds = true
        card.addSublayer(strip)
        for _ in LaunchStrip.columns {
            let column = CALayer()
            column.cornerCurve = .continuous
            strip.addSublayer(column)
            columnLayers.append(column)
        }
        addTitle()
    }

    private func addTitle() {
        let font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        title.string = NSAttributedString(
            string: Self.name,
            attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.92)]
        )
        title.alignmentMode = .center
        title.contentsScale = scale
        title.frame = CGRect(x: 0, y: 28, width: card.bounds.width, height: 24)
        card.addSublayer(title)
    }

    private struct ColumnState {
        let position: CGPoint
        let bounds: CGRect
        let radius: CGFloat
        let color: CGColor
        let opacity: Float
    }

    private func state(of index: Int, progress: CGFloat) -> ColumnState {
        let column = LaunchStrip.column(index, progress: progress)
        let size = CGSize(width: column.width * unit, height: column.height * unit)
        return ColumnState(
            position: CGPoint(x: strip.bounds.midX + column.centerX * unit, y: strip.bounds.midY),
            bounds: CGRect(origin: .zero, size: size),
            radius: min(LaunchStrip.cornerRadius * unit, size.width / 2),
            color: OmniWMBrandMark.pageColor(presence: column.presence),
            opacity: Float(column.opacity)
        )
    }

    // The mark partway through its slide: 0 and 1 both look like the app icon.
    func apply(progress: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, index) in zip(columnLayers, LaunchStrip.columns) {
            let state = state(of: index, progress: progress)
            layer.position = state.position
            layer.bounds = state.bounds
            layer.cornerRadius = state.radius
            layer.backgroundColor = state.color
            layer.opacity = state.opacity
        }
        CATransaction.commit()
    }

    func startAnimation(at start: CFTimeInterval, still: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        card.opacity = 0
        addFade(at: start)
        if !still {
            for (layer, index) in zip(columnLayers, LaunchStrip.columns) {
                addSlide(to: layer, column: index, at: start)
            }
        }
        CATransaction.commit()
    }

    private func addFade(at start: CFTimeInterval) {
        let total = LaunchChoreography.totalDuration
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.0, 1.0, 1.0, 0.0]
        fade.keyTimes = [0, LaunchChoreography.fadeInEnd, LaunchChoreography.fadeOutStart, total]
            .map { NSNumber(value: $0 / total) }
        fade.beginTime = card.convertTime(start, from: nil)
        fade.duration = total
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        card.add(fade, forKey: "opacity")
    }

    private func addSlide(to layer: CALayer, column: Int, at start: CFTimeInterval) {
        let from = state(of: column, progress: 0)
        let to = state(of: column, progress: 1)
        let begin = layer.convertTime(start + LaunchChoreography.slide.lowerBound, from: nil)
        func slide(_ keyPath: String, _ fromValue: Any, _ toValue: Any) {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = fromValue
            animation.toValue = toValue
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.beginTime = begin
            animation.duration = LaunchChoreography.slide.upperBound - LaunchChoreography.slide.lowerBound
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: keyPath)
        }
        slide("position", NSValue(point: from.position), NSValue(point: to.position))
        slide("bounds", NSValue(rect: from.bounds), NSValue(rect: to.bounds))
        slide("cornerRadius", from.radius, to.radius)
        slide("backgroundColor", from.color, to.color)
        slide("opacity", from.opacity, to.opacity)
    }

    func teardown() {
        card.removeAllAnimations()
        for column in columnLayers {
            column.removeAllAnimations()
        }
    }
}
