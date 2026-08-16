//
//  PriceChartView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Charts
import SwiftUI

/// The full-size price chart on Coin Detail.
///
/// Swift Charts here, hand-drawn `Path` for the row sparkline. At 46×24 points the
/// framework's axes, scales and accessibility tree are pure overhead in a scrolling list;
/// at this size they are exactly what you want — real axis labels, a scale that adapts to
/// the data, and a chart VoiceOver can describe.
struct PriceChartView: View {
    let points: [PricePoint]
    var tint: Color = Theme.Colors.accent
    /// Shown on the x-axis. Live ticks want times; a week wants dates.
    var axisFormat: Date.FormatStyle = .dateTime.hour().minute()
    var accessibilityDescription: String = "Price chart"

    var body: some View {
        Chart(points) { point in
            AreaMark(
                x: .value("Time", point.date),
                yStart: .value("Floor", domain.lowerBound),
                yEnd: .value("Price", point.price.doubleValue)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [tint.opacity(0.28), tint.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .interpolationMethod(.monotone)

            LineMark(
                x: .value("Time", point.date),
                y: .value("Price", point.price.doubleValue)
            )
            .foregroundStyle(tint)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) {
                AxisGridLine().foregroundStyle(Theme.Colors.separator.opacity(0.6))
                AxisValueLabel()
                    .font(Theme.Typography.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.Colors.separator.opacity(0.4))
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(date, format: axisFormat)
                            .font(Theme.Typography.caption2)
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                }
            }
        }
        .animation(Theme.Motion.standard, value: points)
        .accessibilityElement()
        .accessibilityLabel(accessibilityDescription)
    }

    /// A padded y-range.
    ///
    /// Left to itself the chart fits the data exactly, so the line touches both edges and a
    /// nearly-flat series becomes a jagged full-height mess — the same problem the row
    /// sparkline solves with its flatness floor. Five percent of headroom, and a minimum
    /// span for a series that barely moves.
    private var domain: ClosedRange<Double> {
        let values = points.map(\.price.doubleValue)
        guard let lowest = values.min(), let highest = values.max() else { return 0...1 }

        let magnitude = Swift.max(abs(highest), abs(lowest))
        let span = highest - lowest
        let minimumSpan = Swift.max(magnitude * 0.004, 0.000001)
        let effective = Swift.max(span, minimumSpan)
        let padding = effective * 0.12
        let middle = (highest + lowest) / 2

        return (middle - effective / 2 - padding)...(middle + effective / 2 + padding)
    }
}

#Preview("Price chart") {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let prices: [Double] = [148, 149.2, 148.6, 150.1, 151.4, 150.8, 152.6, 153.9, 153.2, 155.0]
    let points = prices.enumerated().map { index, price in
        PricePoint(
            date: start.addingTimeInterval(Double(index) * 60),
            price: Decimal(price)
        )
    }

    return VStack(spacing: Theme.Spacing.xl) {
        PriceChartView(points: points, tint: Theme.Colors.positive)
            .frame(height: 200)
            .ctCard()

        PriceChartView(
            points: points.map { PricePoint(date: $0.date, price: 100) },
            tint: Theme.Colors.textTertiary
        )
        .frame(height: 120)
        .ctCard()
    }
    .padding(Theme.Spacing.lg)
    .frame(maxHeight: .infinity, alignment: .top)
    .screenBackground()
}
