import AppKit
import SwiftUI

extension View {
  /// The scroll bar Ripcord uses everywhere: a thin thumb shown while scrolling, as Raycast
  /// draws its own. The system's is hidden, since with scroll bars set to always show it's the
  /// thick one in its own gutter whatever the view asks for.
  /// `bottomFade`: how far up from the bottom what scrolls fades out, as ThinScrollView's does.
  func thinScroller(bottomFade: CGFloat = 0) -> some View {
    modifier(ThinScroller(bottomFade: bottomFade))
  }
}

private struct ThinScroller: ViewModifier {
  let bottomFade: CGFloat
  @State private var geometry: ScrollGeometry?
  @State private var isScrolling = false
  @State private var hide: Task<Void, Never>?

  func body(content: Content) -> some View {
    Group {
      // Only where asked for: a mask draws what's under it off screen first.
      if bottomFade > 0 {
        content.mask {
          // Nothing at the top of the list, so the first row isn't dimmed at rest.
          let offset = geometry.map { $0.contentOffset.y + $0.contentInsets.top } ?? 0
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
              .frame(height: min(max(offset, 0), 24))
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
              .frame(height: bottomFade)
          }
        }
      } else {
        content
      }
    }
    // .never, not .hidden: .hidden still draws the system's when it's set to always show.
    .scrollIndicators(.never)
    // Shown as the offset moves rather than on scroll phases, which a List never reports.
    .onScrollGeometryChange(for: ScrollGeometry.self) {
      $0
    } action: { old, new in
      geometry = new
      if old.contentOffset != new.contentOffset { showForAMoment() }
    }
    .overlay(alignment: .topTrailing) {
      ScrollThumb(geometry: geometry).opacity(isScrolling ? 1 : 0)
    }
  }

  private func showForAMoment() {
    if !isScrolling { withAnimation(.easeOut(duration: 0.15)) { isScrolling = true } }
    hide?.cancel()
    hide = Task {
      // A pause first, so it doesn't blink between flicks of the wheel.
      try? await Task.sleep(for: .seconds(0.4))
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.2)) { isScrolling = false }
    }
  }
}

private struct ScrollThumb: View {
  let geometry: ScrollGeometry?

  var body: some View {
    if let geometry {
      let insets = geometry.contentInsets.top + geometry.contentInsets.bottom
      let scrollable = geometry.contentSize.height + insets - geometry.containerSize.height
      if scrollable > 1 {
        // Clear of rounded corners and the edges of what's around it.
        let margin: CGFloat = 12
        let track = geometry.containerSize.height - margin * 2
        let visible = geometry.containerSize.height / (geometry.contentSize.height + insets)
        let height = max(24, track * visible)
        let offset = geometry.contentOffset.y + geometry.contentInsets.top
        let progress = min(max(offset / scrollable, 0), 1)
        Capsule()
          .fill(Color.primary.opacity(0.25))
          .frame(width: 4, height: height)
          .offset(y: margin + (track - height) * progress)
          .padding(.trailing, 4)
          .allowsHitTesting(false)
      }
    }
  }
}

/// ThinScroller for AppKit, as the panel's result list is: the same thumb, shown as the offset
/// moves, by the wheel or by keys, with no system scroll bar under it.
final class ThinScrollView: NSScrollView {
  private let thumb = Thumb()
  private var shownOrigin = NSPoint.zero
  private var hide: Task<Void, Never>?
  /// How far up from the bottom rows fade out, as Raycast's do under its footer; at the top
  /// they fade once scrolled. A mask rather than a color over them: the panel is glass.
  var bottomFade: CGFloat = 0
  private let edgeFade = CAGradientLayer()

  override init(frame: NSRect) {
    super.init(frame: frame)
    hasVerticalScroller = false
    wantsLayer = true
    edgeFade.colors = [CGColor.clear, CGColor.black, CGColor.black, CGColor.clear]
    thumb.wantsLayer = true
    thumb.layer?.opacity = 0
    addSubview(thumb)
  }

  required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    updateEdgeFade()
  }

  private func updateEdgeFade() {
    guard bottomFade > 0, bounds.height > 0 else { return }
    if layer?.mask !== edgeFade { layer?.mask = edgeFade }
    // Nothing at the top of the list, so the first row isn't dimmed at rest.
    let top = min(max(contentView.bounds.origin.y + contentInsets.top, 0), 24)
    CATransaction.begin()
    // Follows the scroll, not after it.
    CATransaction.setDisableActions(true)
    edgeFade.frame = bounds
    // Down from the top, as the flipped view's layer runs.
    edgeFade.startPoint = CGPoint(x: 0.5, y: 0)
    edgeFade.endPoint = CGPoint(x: 0.5, y: 1)
    edgeFade.locations = [0, top / bounds.height, 1 - bottomFade / bounds.height, 1]
      .map { NSNumber(value: $0) }
    CATransaction.commit()
  }

  override func reflectScrolledClipView(_ clipView: NSClipView) {
    super.reflectScrolledClipView(clipView)
    updateEdgeFade()
    guard clipView.bounds.origin != shownOrigin else { return }
    shownOrigin = clipView.bounds.origin
    // ScrollThumb's numbers.
    let insets = contentInsets.top + contentInsets.bottom
    let content = (documentView?.frame.height ?? 0) + insets
    let scrollable = content - bounds.height
    guard scrollable > 1 else { return }
    let margin: CGFloat = 12
    let track = bounds.height - margin * 2
    let height = max(24, track * bounds.height / content)
    let progress = min(max((shownOrigin.y + contentInsets.top) / scrollable, 0), 1)
    // From the top: NSScrollView's coordinates are flipped.
    let top = margin + (track - height) * progress
    thumb.frame = NSRect(x: bounds.width - 8, y: top, width: 4, height: height)
    // Over the clip view, which tiling may put above it.
    if subviews.last !== thumb { addSubview(thumb) }
    fade(to: 1, over: 0.15)
    hide?.cancel()
    hide = Task { @MainActor [weak self] in
      // A pause first, so it doesn't blink between flicks of the wheel.
      try? await Task.sleep(for: .seconds(0.4))
      guard !Task.isCancelled else { return }
      self?.fade(to: 0, over: 0.2)
    }
  }

  /// By Core Animation, off the main thread: AppKit's animator() redrew it on every frame.
  private func fade(to opacity: Float, over duration: CFTimeInterval) {
    guard let layer = thumb.layer, layer.opacity != opacity else { return }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
    fade.toValue = opacity
    fade.duration = duration
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.opacity = opacity
    layer.add(fade, forKey: "fade")
  }

  private final class Thumb: NSView {
    override func draw(_ dirtyRect: NSRect) {
      NSColor(Color.primary.opacity(0.25)).setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}
