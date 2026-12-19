//
//  AlertMapper.swift
//  CryptoTracker
//
//  Phase 7B: alert and notification DTOs ⇄ the domain.
//

import Foundation

nonisolated enum AlertMapper {

    /// nil for a kind this app doesn't know (a later server's): the list skips it rather than failing.
    static func alert(from dto: AlertDTO) -> PriceAlert? {
        guard let kind = AlertKind(rawValue: dto.kind) else { return nil }
        return PriceAlert(
            id: dto.id,
            coinID: dto.coinId,
            kind: kind,
            price: dto.price.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) },
            currency: dto.currency.flatMap(Currency.from(code:)),
            percent: dto.percent,
            repeats: dto.repeat ?? false,
            status: dto.status.flatMap(AlertStatus.init(rawValue:)) ?? .active,
            armed: dto.armed ?? true,
            triggerCount: dto.triggerCount ?? 0
        )
    }

    /// Only the fields of the alert's family: the server refuses a price alert that also carries a percentage.
    /// Money goes out normalised ("65000.50" → "65000.5": the same value, plain digits, never an exponent).
    static func createDTO(from draft: AlertDraft, id: String) -> AlertCreateDTO {
        AlertCreateDTO(
            id: id,
            coinId: draft.coinID,
            kind: draft.kind.rawValue,
            price: draft.kind.isPrice ? draft.price.map(Ledger.text) : nil,
            currency: draft.kind.isPrice ? draft.currency?.code : nil,
            percent: draft.kind.isPrice ? nil : draft.percent.map(roundedPercent),
            repeat: draft.repeats
        )
    }

    /// The server keeps a percentage to 2 decimals; sending more is harmless but would come back different.
    static func roundedPercent(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    static func notification(from dto: NotificationDTO) -> AppNotification {
        AppNotification(
            id: dto.id,
            coinID: dto.coinId ?? dto.data?.coinId,
            title: dto.title,
            body: dto.body,
            createdAt: APIDate.parse(dto.createdAt) ?? .now,
            isRead: dto.readAt != nil
        )
    }

    static func page(from dto: NotificationsPageDTO) -> NotificationsPage {
        NotificationsPage(
            items: dto.notifications.map(notification(from:)),
            unreadCount: dto.unreadCount,
            nextCursor: dto.nextCursor
        )
    }
}
