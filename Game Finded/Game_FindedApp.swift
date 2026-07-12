//
//  Game_FindedApp.swift
//  Game Finded
//
//  Created by Gabriel Ramos on 7/12/26.
//

import SwiftUI

@main
struct Game_FindedApp: App {
    // Created once for the whole app and shared through the environment so every
    // screen reads the same auth session.
    @State private var auth = AuthViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(auth)
        }
    }
}
