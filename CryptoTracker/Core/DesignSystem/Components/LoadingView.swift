//
//  LoadingView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Full-screen loading state: a branded arc spinner plus an optional line of copy.
///
/// For the market list, prefer `CoinListSkeleton` — a skeleton that matches the shape of
/// the incoming content reads as "almost there" where a spinner reads as "stuck".
struct LoadingView: View {
    var message: String?

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            BrandSpinner()
            if let message {
                Text(message)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message ?? "Loading")
    }
}

/// A gradient arc that spins. Falls back to the system indicator under Reduce Motion.
struct BrandSpinner: View {
    var size: CGFloat = 34
    var lineWidth: CGFloat = 3.5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpinning = false

    var body: some View {
        if reduceMotion {
            ProgressView()
                .controlSize(.large)
                .tint(Theme.Colors.accent)
        } else {
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(
                    AngularGradient(
                        colors: [Theme.Colors.gradientStart, Theme.Colors.gradientEnd, Theme.Colors.gradientStart],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .frame(width: size, height: size)
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .onAppear {
                    withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                        isSpinning = true
                    }
                }
        }
    }
}

/// Skeleton stand-in for the market list.
struct CoinListSkeleton: View {
    var rowCount: Int = 8

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { _ in
                CoinRowSkeleton()
                Divider().overlay(Theme.Colors.separator)
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading market")
    }
}

#Preview("Loading") {
    VStack(spacing: Theme.Spacing.xxxl) {
        LoadingView(message: "Loading the market…")
            .frame(height: 160)
        CoinListSkeleton(rowCount: 4)
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .screenBackground()
}
