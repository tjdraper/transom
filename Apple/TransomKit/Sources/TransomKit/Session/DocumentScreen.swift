/// Part of a document's text on its way to the screen.
public enum TextArrival: Equatable, Sendable {
    /// A text that replaces anything shown before. The parts still to come are missing from it.
    case start(DocumentText)
    /// The same text with more of it here.
    case more(DocumentText, arrived: Range<ByteOffset>)
    /// All of it is here, and it can be edited.
    case finish
    /// Changes made by another program or device.
    case changes([Change])
    /// A whole new text, when its changes were too many to send.
    case replacement(DocumentText)
}

/// Shows a document's text and lets a person type in it, without waiting for the session.
protocol DocumentScreen: AnyObject {
    /// Whether anything has been typed that the session hasn't been given.
    var isAhead: Bool { get }
    /// Takes a change to the text, or refuses one from elsewhere because it's ahead.
    func show(_ arrival: TextArrival) -> Bool
}
