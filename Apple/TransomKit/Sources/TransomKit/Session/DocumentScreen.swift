/// Part of a document's text on its way to the screen.
public enum TextArrival: Equatable, Sendable {
    /// The start of a text whose rest is still to come. It replaces anything shown before.
    case start(String)
    /// The next part of it.
    case more(String)
    /// All of it is here, and it can be edited.
    case finish
    /// Changes made by another program or device.
    case changes([Change])
    /// A whole new text, when its changes were too many to send.
    case replacement(String)
}

/// Shows a document's text and lets a person type in it, without waiting for the session.
protocol DocumentScreen: AnyObject {
    /// Whether anything has been typed that the session hasn't been given.
    var isAhead: Bool { get }
    /// Takes a change to the text, or refuses one from elsewhere because it's ahead.
    func show(_ arrival: TextArrival) -> Bool
}
