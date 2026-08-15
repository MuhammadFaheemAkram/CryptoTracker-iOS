//
//  Sparkline.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A compact trend line for a market row.
///
/// Drawn with `Path` rather than Swift Charts: at 56×26 points the chart framework's
/// axes, scales and accessibility tree are pure overhead, and a `Shape` composes into a
/// scrolling list far more cheaply. The full-size chart on Coin Detail does use Swift
/// Charts, where that machinery earns its keep.
struct Sparkline: View {
    let values: [Double]
    var tint: Color = Theme.Colors.accent
    var lineWidth: CGFloat = 1.8
    var showsArea: Bool = true

    var body: some View {
        ZStack {
            if showsArea {
                SparklineShape(values: values, closed: true)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.28), tint.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            SparklineShape(values: values, closed: false)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Normalises a series into the drawing rect.
///
/// Normalisation alone is not enough: rescaling `min…max` to the full height turns a
/// stablecoin drifting by 0.02 % into a mountain range. Anything moving less than
/// `flatThreshold` of its own magnitude is drawn as a centred flat line, which is what
/// that series actually means.
struct SparklineShape: Shape {
    let values: [Double]
    var closed: Bool
    var flatThreshold: Double = 0.001

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else {
            let y = rect.midY
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            return path
        }

        let lowest = values.min() ?? 0
        let highest = values.max() ?? 0
        let span = highest - lowest
        let magnitude = Swift.max(abs(highest), abs(lowest))
        let isFlat = span <= 0 || magnitude == 0 || (span / magnitude) < flatThreshold
        let stepX = rect.width / CGFloat(values.count - 1)

        func point(_ index: Int) -> CGPoint {
            let value = values[index]
            let ratio = isFlat ? 0.5 : (value - lowest) / span
            return CGPoint(
                x: rect.minX + CGFloat(index) * stepX,
                y: rect.maxY - CGFloat(ratio) * rect.height
            )
        }

        path.move(to: point(0))
        for index in 1..<values.count {
            path.addLine(to: point(index))
        }

        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

#Preview("Sparklines") {
    let rising: [Double] = [12, 11.4, 12.8, 12.2, 13.9, 13.1, 15.2, 16.4]
    let falling: [Double] = [16, 15.2, 15.6, 14.1, 14.4, 13.0, 12.6, 11.8]

    return VStack(spacing: Theme.Spacing.xl) {
        Sparkline(values: rising, tint: Theme.Colors.positive)
            .frame(width: 120, height: 48)
        Sparkline(values: falling, tint: Theme.Colors.negative)
            .frame(width: 120, height: 48)
        Sparkline(values: [10, 10, 10], tint: Theme.Colors.textTertiary)
            .frame(width: 120, height: 48)
    }
    .padding(Theme.Spacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .screenBackground()
}
