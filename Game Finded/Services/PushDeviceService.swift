//
//  PushDeviceService.swift
//  Game Finded
//
//  Sends the current APNs token to Supabase after authentication. The token is
//  kept in memory only; Apple can rotate it, so the app registers again at every
//  authorized launch instead of shipping or persisting customer/device records.
//

import Foundation
import Supabase

protocol PushDeviceServicing {
    func register(deviceToken: String) async throws
    func unregisterCurrentDevice() async throws
}

struct PushDeviceService: PushDeviceServicing {
    private let client = SupabaseManager.shared.client

    func register(deviceToken: String) async throws {
        try await client
            .rpc("register_push_device", params: PushDeviceParams(
                p_device_token: deviceToken,
                p_environment: PushRegistration.environment,
                p_bundle_id: PushRegistration.bundleId
            ))
            .execute()
    }

    func unregisterCurrentDevice() async throws {
        guard let token = await PushTokenRegistry.shared.currentToken else { return }
        try await client
            .rpc("unregister_push_device", params: PushDeviceParams(
                p_device_token: token,
                p_environment: PushRegistration.environment,
                p_bundle_id: PushRegistration.bundleId
            ))
            .execute()
    }
}

private struct PushDeviceParams: Encodable {
    let p_device_token: String
    let p_environment: String
    let p_bundle_id: String
}

enum PushRegistration {
    #if DEBUG
    static let environment = "sandbox"
    #else
    static let environment = "production"
    #endif

    static var bundleId: String {
        Bundle.main.bundleIdentifier ?? "Soccer.Game-Finded"
    }

    static func tokenString(from data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class PushTokenRegistry {
    static let shared = PushTokenRegistry()
    private(set) var currentToken: String?

    func receive(_ data: Data) {
        currentToken = PushRegistration.tokenString(from: data)
    }
}
