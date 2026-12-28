import SwiftUI

/// Aspeto do sistema 26, com um equivalente nos anteriores.
extension View {
    @ViewBuilder public func floatingSurface(in shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26, macOS 26, *) { glassEffect(in: shape) } else { background(.regularMaterial, in: shape) }
    }

    @ViewBuilder public func prominentButton() -> some View {
        if #available(iOS 26, macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    @ViewBuilder public func bottomBar(@ViewBuilder _ content: () -> some View) -> some View {
        if #available(iOS 26, macOS 26, *) {
            safeAreaBar(edge: .bottom, content: content)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) { content().padding(.top, 12).frame(maxWidth: .infinity).background(.bar) }
        }
    }

    @ViewBuilder public func pageSizedSheet() -> some View {
        if #available(iOS 18, macOS 15, *) { presentationSizing(.page) } else { self }
    }

    /// Afasta-se dos botões da janela, que só existem no iPad desde o sistema 26.
    @ViewBuilder public func clearOfWindowControls() -> some View {
        #if os(iOS)
        if #available(iOS 26, *) { containerCornerOffset(.leading, sizeToFit: true) } else { self }
        #else
        self
        #endif
    }
}
