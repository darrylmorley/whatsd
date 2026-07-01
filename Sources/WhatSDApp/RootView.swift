import SwiftUI
import WhatSDAppKit

/// The popover's root. Observes the font-scale store and injects the current
/// multiplier into the environment, so moving the Settings slider live-resizes
/// the whole panel.
struct RootView: View {
    @ObservedObject var store: CardStore
    @ObservedObject var uiState: UIState
    @ObservedObject private var fontScale = FontScaleStore.shared

    var body: some View {
        ContentView(store: store, uiState: uiState)
            .environment(\.fontScale, fontScale.fontSize)
    }
}
