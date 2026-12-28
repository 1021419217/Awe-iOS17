// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import SwiftUI

/// 看视频时长按画面：两边是倍速，中间出轮盘。
/// - 左右各 30%：按住 2 倍，左右滑换挡，往下滑锁定，松手后保持这个速度。
/// - 中间 40%：按住冒出轮盘，往一个方向滑高亮那颗，松手执行；松在中间就收起。
/// 识别器装在整个画面外层，压在文案或玻璃条上也算。
struct SpeedHold {
    let pool: PlayerPool
    @Binding var locks: Bool
    /// 画面宽度，用来分左右两边和中间
    let width: CGFloat
    /// 中间长按走轮盘：按下、手指移动、松手
    let wheel: WheelHold
    let allows: () -> Bool

    static let range: ClosedRange<Float> = 0.25...3
    private static let gear: CGFloat = 34, pull: CGFloat = 54
    /// 中间多宽算轮盘区（两边各留 30%）
    private static let middle: ClosedRange<CGFloat> = 0.3...0.7

    final class Coordinator {
        enum Mode { case none, speed, wheel }
        var mode = Mode.none
        var origin = CGPoint.zero
        let hit = UIImpactFeedbackGenerator(style: .medium), tick = UISelectionFeedbackGenerator()
    }

    @MainActor func handle(_ g: UILongPressGestureRecognizer, at local: CGPoint, c: Coordinator) {
        switch g.state {
        case .began:
            guard allows() else { c.mode = .none; return }
            let frac = width > 0 ? local.x / width : 0.5
            if Self.middle.contains(frac) {
                c.mode = .wheel
                wheel.began(local)
            } else {
                c.mode = .speed
                c.origin = local
                locks = false
                pool.boost = 2
                // 暂停着长按：直接用倍速放起来，松手后接着放
                if pool.clock.isPaused { pool.resume() }
                // 开始的那下震动交给 SwiftUI 的 sensoryFeedback（更稳），这里只把后面锁定/松手的发生器预热好
                c.hit.prepare()
                c.tick.prepare()
            }
        case .changed:
            switch c.mode {
            case .wheel: wheel.moved(local)
            case .speed:
                let down = local.y - c.origin.y > Self.pull
                if down != locks { locks = down; c.hit.impactOccurred(intensity: 0.7) }
                // 往下锁的时候手会歪，挡位不再跟着变
                guard !down else { return }
                let steps = Float(((local.x - c.origin.x) / Self.gear).rounded(.towardZero))
                let speed = min(max(2 + steps * 0.25, Self.range.lowerBound), Self.range.upperBound)
                if speed != pool.boost { pool.boost = speed; c.tick.selectionChanged(); c.tick.prepare() }
            case .none: break
            }
        case .ended, .cancelled, .failed:
            switch c.mode {
            case .wheel: wheel.ended()
            case .speed:
                if g.state == .ended, locks, let b = pool.boost { pool.rate = b }
                pool.boost = nil
                locks = false
                c.hit.impactOccurred()
            case .none: break
            }
            c.mode = .none
        default: break
        }
    }
}

/// iOS 17 没有 UIGestureRecognizerRepresentable（iOS 18+），把长按识别器挂到 keyWindow 上，
/// 用目标视图的窗口原点把坐标换回画面坐标系；cancelsTouchesInView=false 不挡点击与滚动。
struct SpeedBridge: UIViewRepresentable {
    let hold: SpeedHold
    let origin: CGPoint

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let state = SpeedHold.Coordinator()
        let recognizer = UILongPressGestureRecognizer()
        var hold: SpeedHold?
        var origin: CGPoint = .zero

        override init() {
            super.init()
            recognizer.minimumPressDuration = 0.35
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            recognizer.addTarget(self, action: #selector(fire(_:)))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc func fire(_ g: UILongPressGestureRecognizer) {
            guard let hold else { return }
            let global = g.location(in: nil)
            let local = CGPoint(x: global.x - origin.x, y: global.y - origin.y)
            let c = state
            Task { @MainActor in hold.handle(g, at: local, c: c) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        let c = context.coordinator
        DispatchQueue.main.async {
            guard let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) else { return }
            window.addGestureRecognizer(c.recognizer)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.hold = hold
        context.coordinator.origin = origin
    }

    func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
    }
}

/// 轮盘手势的回调：按下在哪、手指移到哪、松手
struct WheelHold {
    var began: (CGPoint) -> Void = { _ in }
    var moved: (CGPoint) -> Void = { _ in }
    var ended: () -> Void = {}
}

extension Float {
    /// 2× / 1.25×
    var speed: String { "\(Double(self).formatted(.number.precision(.fractionLength(0...2))))×" }
}

/// 按住时的提示，平时就在玻璃条里；面板开着、玻璃条收起来的时候单独浮在画面上
struct SpeedLabel: View {
    let speed: Float
    let locks: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: locks ? "lock.fill" : "forward.fill").font(.footnote).contentTransition(.symbolEffect(.replace))
                .frame(width: 20)
            Text(speed.speed).font(.title3.weight(.semibold)).monospacedDigit().contentTransition(.numericText(value: Double(speed)))
            Text(locks ? "松手后保持" : "左右换挡，下滑锁定").font(.footnote).foregroundStyle(.white.opacity(0.65)).contentTransition(.opacity)
        }
        .foregroundStyle(.white)
        .animation(.snappy(duration: 0.18), value: speed)
        .animation(.snappy(duration: 0.18), value: locks)
        .accessibilityElement(children: .combine)
    }
}
