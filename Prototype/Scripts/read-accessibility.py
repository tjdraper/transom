#!/usr/bin/env python3
"""Reads the Linux view the way Orca does, through AT-SPI, and prints what it says about each line."""
import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi  # noqa: E402


def find_editor(node, depth=0):
    if node is None or depth > 8:
        return None
    if node.get_name() == "Editor":
        return node
    for index in range(node.get_child_count()):
        found = find_editor(node.get_child_at_index(index), depth + 1)
        if found:
            return found
    return None


desktop = Atspi.get_desktop(0)
for index in range(desktop.get_child_count()):
    application = desktop.get_child_at_index(index)
    if application and application.get_name() == "transom-prototype":
        editor = find_editor(application)
        text = editor.get_text_iface()
        print("role:", editor.get_role_name(), "| characters:", Atspi.Text.get_character_count(text))
        caret = Atspi.Text.get_caret_offset(text)
        print("caret:", caret, "| selections:", Atspi.Text.get_n_selections(text))
        offset = 0
        for _ in range(12):
            line = Atspi.Text.get_string_at_offset(text, offset, Atspi.TextGranularity.LINE)
            print(f"  {line.start_offset}-{line.end_offset}: {line.content.rstrip()}")
            if line.end_offset <= offset:
                break
            offset = line.end_offset
        word = Atspi.Text.get_string_at_offset(text, caret, Atspi.TextGranularity.WORD)
        print("word at caret:", repr(word.content))
        break
else:
    print("The prototype isn't on the accessibility bus")
