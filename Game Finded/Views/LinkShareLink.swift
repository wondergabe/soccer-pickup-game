//
//  LinkShareLink.swift
//  Game Finded
//
//  One reusable share control for every kickr link. Give it a `ShareLinkKind` and a
//  label; it wires up a `ShareLink` with the kind's URL, message, subject, and a
//  `SharePreview` built from the branded `ShareCard` image — which is what makes the
//  link land as a polished card in Messages instead of a bare domain chip.
//
//  The card image is rasterized once per kind in a `.task` and cached, so a busy
//  parent (a Realtime-updating detail screen, a per-second countdown) never re-renders
//  the bitmap on every pass. Until it's ready, the app logo stands in.
//

import SwiftUI

struct LinkShareLink<Label: View>: View {
    let kind: ShareLinkKind
    private let label: Label

    @State private var cardImage: Image?

    init(kind: ShareLinkKind, @ViewBuilder label: () -> Label) {
        self.kind = kind
        self.label = label()
    }

    var body: some View {
        ShareLink(
            item: kind.url,
            subject: Text(kind.subject),
            message: Text(kind.message),
            preview: SharePreview(kind.title,
                                  image: cardImage ?? Self.fallback,
                                  icon: Self.fallback)
        ) {
            label
        }
        // Render (and cache) the branded card off the layout path; re-render only
        // when the kind actually changes, not on every countdown tick.
        .task(id: kind) { cardImage = ShareCardRenderer.image(for: kind) }
    }

    /// The shipped logo mark, used for the small icon and as the image placeholder
    /// while the card rasterizes.
    private static var fallback: Image { Image("LogoMark") }
}
