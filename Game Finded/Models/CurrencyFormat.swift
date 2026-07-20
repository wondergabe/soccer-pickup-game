//
//  CurrencyFormat.swift
//  Game Finded
//
//  The single money formatter for the app. Amounts are stored as integer cents;
//  this turns them into a localized currency string (e.g. 18000 → "$180.00").
//  Keeping one formatter here means the ledger and any other money display read
//  the same way.
//

import Foundation

enum CurrencyFormat {

    /// Formats an integer-cents amount as a localized currency string.
    /// - Parameters:
    ///   - cents: The amount in minor units (cents).
    ///   - currency: An ISO 4217 code (e.g. "usd" / "USD"); defaults to USD.
    static func string(cents: Int, currency: String = "USD") -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency.uppercased()
        let amount = Decimal(cents) / 100
        return formatter.string(from: amount as NSDecimalNumber)
            ?? "\(currency.uppercased()) \(amount)"
    }
}
