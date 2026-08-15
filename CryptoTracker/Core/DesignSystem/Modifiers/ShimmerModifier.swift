//
//  ShimmerModifier.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Sweeps a soft highlight across a view — the skeleton-loading effect used while the
/// market seed loads.
///
/// The highlight is masked by the content's own alpha, so it follows whatever shape it is
/// applied to. It stops entirely when Reduce Motion is on: a looping animation with no
/// end state is exactly what that setting exists to suppress.
struct ShimmerModifier: ViewModifier {
    var isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    private var shouldAnimate: Bool { isActive && !reduceMotion }

    func body(content: Content) -> some View {
        content
            .overlay {
                if shouldAnimate {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * 0.55)
                        .offset(x: phase * proxy.size.width * 1.4)
                    }
                    .allowsHitTesting(false)
                }
            }
            .mask(content)
            .onAppear {
                guard shouldAnimate else { return }
                withAnimation(.linear(duration: 1.15).repeatForever(autoreverses: false)) {
                    phase = 1.2
                }
            }
    }
}

extension View {
    /// Applies the skeleton shimmer sweep.
    func shimmering(_ isActive: Bool = true) -> some View {
        modifier(ShimmerModifier(isActive: isActive))
    }
}
