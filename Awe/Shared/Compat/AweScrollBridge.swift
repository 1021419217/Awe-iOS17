// SPDX-License-Identifier: GPL-3.0-only
// iOS 17 滚动兼容：不替换 UIScrollView.delegate（避免破坏 SwiftUI 的 scrollTargetBehavior），
// 只用 KVO 观察 contentOffset / contentSize，提供 iOS 18 的 scrollPosition / onScrollPhaseChange 等价能力。
import SwiftUI
import UIKit

struct AweScrollInfo {
    var offset: CGPoint
    var contentSize: CGSize
    var viewport: CGSize
    var phase: AweScrollPhase
    var isDragging: Bool
}

@MainActor
final class AweScrollBridge: ObservableObject {
    private weak var scrollView: UIScrollView?
    private var offsetObs: NSKeyValueObservation?
    private var sizeObs: NSKeyValueObservation?
    private var idleWork: DispatchWorkItem?
    private var programmaticUntil: Date = .distantPast
    private var lastOffset: CGPoint = .zero
    private var lastChangeAt: Date = .distantPast

    /// 每次偏移变化都会回调（含用户拖拽与代码滚动）
    var onScroll: ((AweScrollInfo) -> Void)?
    /// 停稳后回调一次
    var onIdle: ((AweScrollInfo) -> Void)?

    func attach(_ sv: UIScrollView?) {
        guard let sv else {
            offsetObs = nil
            sizeObs = nil
            scrollView = nil
            return
        }
        guard scrollView !== sv else { return }
        attach(nil)
        scrollView = sv
        lastOffset = sv.contentOffset
        offsetObs = sv.observe(\.contentOffset, options: [.initial, .new]) { [weak self] sv, _ in
            Task { @MainActor in self?.changed(sv) }
        }
        sizeObs = sv.observe(\.contentSize, options: [.new]) { [weak self] sv, _ in
            Task { @MainActor in self?.changed(sv) }
        }
    }

    private func cancelIdle() {
        idleWork?.cancel()
        idleWork = nil
    }

    private func changed(_ sv: UIScrollView) {
        let now = Date()
        let isProgrammatic = now < programmaticUntil
        let moved = abs(sv.contentOffset.x - lastOffset.x) > 0.5 || abs(sv.contentOffset.y - lastOffset.y) > 0.5
        let isDragging = !isProgrammatic && moved && now.timeIntervalSince(lastChangeAt) < 0.12
        lastOffset = sv.contentOffset
        if moved { lastChangeAt = now }
        let phase: AweScrollPhase = isDragging ? .interacting : (isProgrammatic ? .decelerating : .idle)
        let info = AweScrollInfo(
            offset: sv.contentOffset,
            contentSize: sv.contentSize,
            viewport: sv.bounds.size,
            phase: phase,
            isDragging: isDragging
        )
        onScroll?(info)
        cancelIdle()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, let sv = self.scrollView else { return }
                self.onIdle?(AweScrollInfo(
                    offset: sv.contentOffset,
                    contentSize: sv.contentSize,
                    viewport: sv.bounds.size,
                    phase: .idle,
                    isDragging: false
                ))
            }
        }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    func scrollTo(y: CGFloat, animated: Bool = true) {
        guard let sv = scrollView else { return }
        programmaticUntil = Date().addingTimeInterval(animated ? 0.45 : 0.08)
        let maxY = max(sv.contentSize.height - sv.bounds.height, 0)
        sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: min(max(y, 0), maxY)), animated: animated)
        if !animated { changed(sv) }
    }

    func scrollTo(x: CGFloat, animated: Bool = true) {
        guard let sv = scrollView else { return }
        programmaticUntil = Date().addingTimeInterval(animated ? 0.45 : 0.08)
        let maxX = max(sv.contentSize.width - sv.bounds.width, 0)
        sv.setContentOffset(CGPoint(x: min(max(x, 0), maxX), y: sv.contentOffset.y), animated: animated)
        if !animated { changed(sv) }
    }

    func scrollTo(edge: Edge, animated: Bool = true) {
        guard let sv = scrollView else { return }
        switch edge {
        case .bottom: scrollTo(y: sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom, animated: animated)
        case .top: scrollTo(y: -sv.adjustedContentInset.top, animated: animated)
        case .leading: scrollTo(x: -sv.adjustedContentInset.left, animated: animated)
        case .trailing: scrollTo(x: sv.contentSize.width - sv.bounds.width + sv.adjustedContentInset.right, animated: animated)
        }
    }
}

private struct AweScrollViewFinder: UIViewRepresentable {
    let attach: (UIScrollView?) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isHidden = true
        v.isUserInteractionEnabled = false
        DispatchQueue.main.async { attach(v.aweHostScrollView) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async { attach(uiView.aweHostScrollView) }
    }
}

extension UIView {
    fileprivate var aweHostScrollView: UIScrollView? {
        var cur = superview
        while let v = cur {
            if let s = v as? UIScrollView { return s }
            cur = v.superview
        }
        return nil
    }
}

extension View {
    /// 挂在 ScrollView 上，用来拿 iOS 17 下的滚动位置/相位
    func aweScrollBridge(_ bridge: AweScrollBridge) -> some View {
        background { AweScrollViewFinder { bridge.attach($0) } }
    }
}
