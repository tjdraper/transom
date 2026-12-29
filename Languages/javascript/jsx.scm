; Tags in JavaScript and TypeScript. One in lowercase is HTML's own, and others are components.

(jsx_opening_element name: (_) @tag)
(jsx_closing_element name: (_) @tag)
(jsx_self_closing_element name: (_) @tag)
(jsx_namespace_name (identifier) @tag)
(jsx_opening_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_self_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
((jsx_opening_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_self_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))

(jsx_opening_element ["<" ">"] @punctuation)
(jsx_closing_element ["</" ">"] @punctuation)
(jsx_self_closing_element ["<" "/>"] @punctuation)

(jsx_attribute (property_identifier) @attribute)
(jsx_attribute (jsx_namespace_name (identifier) @attribute))
(jsx_text) @plain
(html_character_reference) @escape
