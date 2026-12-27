import AppKit

extension Notification.Name {
    /// Distributed Notification for DockTilePlugin to update icon
    ///
    /// Ghostty -> DockTilePlugin
    static let ghosttyIconDidChange = Notification.Name("io.github.osc508.ectoplasm.iconDidChange")
}
