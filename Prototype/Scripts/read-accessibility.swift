// Reads the Mac view the way VoiceOver does, through the accessibility API, and prints each line.
import AppKit
import ApplicationServices

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func ask(_ element: AXUIElement, _ name: String, _ parameter: CFTypeRef) -> CFTypeRef? {
    var value: CFTypeRef?
    let status = AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value)
    return status == .success ? value : nil
}

func findEditor(_ element: AXUIElement, depth: Int = 0) -> AXUIElement? {
    if attribute(element, kAXRoleAttribute) as? String == kAXTextAreaRole { return element }
    guard depth < 6, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    return children.lazy.compactMap { findEditor($0, depth: depth + 1) }.first
}

guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.executableURL?.lastPathComponent == "TransomPrototype" }),
    let editor = findEditor(AXUIElementCreateApplication(app.processIdentifier))
else {
    print("No editor found. Trusted for accessibility: \(AXIsProcessTrusted())")
    exit(1)
}
print("characters:", attribute(editor, kAXNumberOfCharactersAttribute) ?? "none")
print("caret line:", attribute(editor, kAXInsertionPointLineNumberAttribute) ?? "none")
for line in 0..<12 {
    guard let range = ask(editor, kAXRangeForLineParameterizedAttribute, line as CFNumber) else { continue }
    let string = ask(editor, kAXStringForRangeParameterizedAttribute, range) as? String ?? "none"
    var bounds = CGRect.zero
    if let value = ask(editor, kAXBoundsForRangeParameterizedAttribute, range) {
        AXValueGetValue(value as! AXValue, .cgRect, &bounds)
    }
    print("  \(line + 1): \(string.trimmingCharacters(in: .newlines))  [\(Int(bounds.minX)), \(Int(bounds.minY)), \(Int(bounds.width))×\(Int(bounds.height))]")
}
