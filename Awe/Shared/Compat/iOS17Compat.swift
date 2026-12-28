// SPDX-License-Identifier: GPL-3.0-only
// iOS 17 兼容层：把 iOS 18/26 的 SwiftUI/UIKit 接口映射到 iOS 17 可用实现。
import SwiftUI
import UIKit

// MARK: - 玻璃材质

extension View {
    /// iOS 26 glassEffect 的 iOS 17 近似：超薄材质 + 内高光描边 + 轻阴影
    func aweGlass<S: InsettableShape>(enabled: Bool = true, in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(AweGlassModifier(shape: shape, tint: tint, enabled: enabled))
    }

    func aweGlass<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        aweGlass(enabled: true, in: shape, tint: tint, interactive: interactive)
    }
}

private struct AweGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let enabled: Bool

    func body(content: Content) -> some View {
        content.background {
            if enabled {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint) }
                    shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.8)
                    shape.strokeBorder(.black.opacity(0.06), lineWidth: 0.5).offset(y: 0.5)
                }
                .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
            }
        }
    }
}

/// iOS 26 GlassEffectContainer 的兼容容器：仅承载布局
struct AweGlassContainer<Content: View>: View {
    let spacing: CGFloat?
    let content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View { content }
}

/// iOS 26 .buttonStyle(AweGlassButtonStyle())
struct AweGlassButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                Capsule().fill(prominent ? AnyShapeStyle(.white.opacity(0.24)) : AnyShapeStyle(.ultraThinMaterial))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(prominent ? 0.35 : 0.22), lineWidth: 0.8))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// iOS 26 .buttonStyle(AweGlassProminentButtonStyle())
struct AweGlassProminentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AweGlassButtonStyle(prominent: true).makeBody(configuration: configuration)
    }
}

// MARK: - 几何变化监听（iOS 18 onGeometryChange）

private struct AweGeometryKey<T: Equatable>: PreferenceKey {
    static var defaultValue: T? { nil }
    static func reduce(value: inout T?, nextValue: () -> T?) {
        value = nextValue() ?? value
    }
}

extension View {
    func aweOnGeometryChange<T: Equatable>(
        for type: T.Type,
        _ transform: @escaping (GeometryProxy) -> T,
        action: @escaping (T) -> Void
    ) -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: AweGeometryKey<T>.self, value: transform(geo))
            }
        }
        .onPreferenceChange(AweGeometryKey<T>.self) { value in
            if let value { action(value) }
        }
    }

    /// iOS 18 的 .symbolEffect(.rotate, options: .repeat(.continuous)) 在 iOS 17 不可用
    @ViewBuilder
    func aweRotateContinuous(isActive: Bool) -> some View {
        if #available(iOS 18.0, *) {
            self.symbolEffect(.rotate, options: .repeat(.continuous).speed(2), isActive: isActive)
        } else {
            self
        }
    }

    @ViewBuilder
    func aweRotateOnce<V: Equatable>(value: V) -> some View {
        if #available(iOS 18.0, *) {
            self.symbolEffect(.rotate, value: value)
        } else {
            self
        }
    }

    func aweVariableContinuous(isActive: Bool) -> some View {
        if #available(iOS 18.0, *) {
            return AnyView(self.symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: isActive))
        } else {
            return AnyView(self.symbolEffect(.variableColor.iterative, isActive: isActive))
        }
    }
}

// MARK: - Zoom 转场（iOS 18+ 保留原生，iOS 17 退化为普通转场）

extension View {
    @ViewBuilder
    func aweNavigationTransition<SourceID: Hashable>(sourceID: SourceID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.aweNavigationTransition(sourceID: sourceID, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func aweMatchedTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.aweMatchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func aweMatchedTransitionSource<ID: Hashable, C: View>(id: ID, in namespace: Namespace.ID, @ViewBuilder clip: (AnyView) -> C) -> some View {
        if #available(iOS 18.0, *) {
            self.aweMatchedTransitionSource(id: id, in: namespace) { view in clip(AnyView(view)) }
        } else {
            self
        }
    }
}

// MARK: - 弹簧动画（iOS 18 UIView.aweSpring(duration:bounce:)）

extension UIView {
    static func aweSpring(
        duration: TimeInterval,
        bounce: CGFloat,
        options: UIView.AnimationOptions = [],
        animations: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        // damping = 1 - bounce 近似 UIKit 的参数映射
        let damping: CGFloat = max(0.1, 1 - bounce)
        UIView.animate(
            withDuration: duration,
            delay: 0,
            usingSpringWithDamping: damping,
            initialSpringVelocity: 0,
            options: options,
            animations: animations,
            completion: completion
        )
    }
}

// MARK: - 滚动位置与相位兼容（iOS 18 ScrollPosition / onScrollPhaseChange）

/// 记录需要滚动到的目标，配合 ScrollViewReader 使用
@MainActor
final class AweScrollTarget: ObservableObject {
    @Published var edge: Edge?
    @Published var id: AnyHashable?
    @Published var tick = 0

    func scrollTo(edge: Edge, animated: Bool = true) {
        self.edge = edge
        tick += 1
    }

    func scrollTo(id: some Hashable, animated: Bool = true) {
        self.id = AnyHashable(id)
        tick += 1
    }
}

/// 兼容 iOS 18 onScrollPhaseChange 的粗略相位
enum AweScrollPhase: Equatable {
    case idle, tracking, interacting, decelerating
}

// MARK: - 其他零散高版本接口

/// iOS 18 .toolbar(removing: .title)
struct AweToolbarTitleRemover: ViewModifier {
    let hide: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.toolbar(removing: hide ? .title : nil)
        } else {
            content
        }
    }
}

/// iOS 17.4 UIButton.performPrimaryAction()
enum AwePrimaryAction {
    static func fire(_ button: UIButton) {
        if #available(iOS 17.4, *) {
            button.performPrimaryAction()
        } else {
            button.sendActions(for: .touchUpInside)
        }
    }
}
