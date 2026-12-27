import SwiftUI
import GhosttyKit
import Combine

/// The app's icon. Ghostty cycles through variants here; this app has one.
struct CyclingIconView: View {
    @EnvironmentObject var viewModel: AboutViewModel

    var body: some View {
        ZStack {
            iconView(for: viewModel.currentIcon)
                .id(viewModel.currentIcon)
        }
        .animation(.easeInOut(duration: 0.5), value: viewModel.currentIcon)
        .frame(height: 128)
        .onHover { hovering in
            viewModel.isHovering = hovering
        }
        .accessibilityLabel("Ectoplasm Application Icon")
    }

    @ViewBuilder
    private func iconView(for icon: Ghostty.MacOSIcon?) -> some View {
        let iconImage: Image = switch icon?.assetName {
        case let assetName?: Image(assetName)
        case nil: ghosttyIconImage()
        }

        iconImage
            .resizable()
            .scaledToFit()
    }
}
