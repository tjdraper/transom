(emphasis) @emphasis
(strong_emphasis) @strong
(code_span) @code
(emphasis_delimiter) @punctuation
(strikethrough (emphasis_delimiter) @punctuation)

(link_label) @namespace
(link_destination) @link
(link_title) @string
[(uri_autolink) (email_autolink)] @link

(inline_link ["[" "]" "(" ")"] @punctuation)
(image ["!" "[" "]" "(" ")"] @punctuation)
(full_reference_link ["[" "]"] @punctuation)
(collapsed_reference_link ["[" "]"] @punctuation)
(shortcut_link ["[" "]"] @punctuation)
(link_label ["[" "]"] @punctuation)

[(backslash_escape) (hard_line_break) (entity_reference) (numeric_character_reference)] @escape
