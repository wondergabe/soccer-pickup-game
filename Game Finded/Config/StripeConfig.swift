//
//  StripeConfig.swift
//  Game Finded
//
//  Client-side Stripe / Apple Pay values. The publishable key is a *public* key
//  (like the Supabase anon key) and is safe to ship — the secret key lives only
//  in the Supabase edge functions. Kept in its own file so it's easy to swap.
//

import Foundation

enum StripeConfig {
    /// Live publishable key from Stripe → Developers → API keys.
    /// Publishable keys are intentionally embedded in client applications.
    static let publishableKey = "pk_live_51TsfqbI9MNwzp9XXI39YocnbydRkqQXjomYuxikosYjsuXgmiU0bYKHEBrjRPgGxoVlgeXXToWnJ3Igm1xoso7DZ00jcfrcFYr"

    /// Apple Pay merchant identifier created via Xcode → Signing & Capabilities →
    /// Apple Pay. Must match the one registered with Stripe.
    static let merchantId = "merchant.Soccer.Game-Finded"

    /// Shown in the Apple Pay / PaymentSheet header.
    static let merchantDisplayName = "kickr"

    static let merchantCountryCode = "US"
}
