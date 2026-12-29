; CSS, unless `lang` names one of the languages built on it.
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#not-match? @_tag "\\slang *= *[\"']?(scss|less|postcss)\\b")
  (#set! injection.language "css"))
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?scss\\b")
  (#set! injection.language "scss"))
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?less\\b")
  (#set! injection.language "less"))
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?postcss\\b")
  (#set! injection.language "postcss"))

; JavaScript, unless its type or `lang` says it's something else.
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#not-match? @_tag "\\stype *=(?! *[\"']?(module|(text|application)/javascript)\\b)")
  (#not-match? @_tag "\\slang *= *[\"']?(ts|typescript|tsx)\\b")
  (#set! injection.language "javascript"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\stype *= *[\"']?(application/(ld\\+)?json|importmap|speculationrules)\\b")
  (#set! injection.language "json"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?(ts|typescript)\\b")
  (#set! injection.language "typescript"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?tsx\\b")
  (#set! injection.language "tsx"))

; onclick="…". The CSS parser can't read a style attribute's bare declarations, so those stay strings.
((attribute
  (attribute_name) @_name
  [(attribute_value) @injection.content
   (quoted_attribute_value (attribute_value) @injection.content)])
  (#match? @_name "^[Oo][Nn][A-Za-z]+$")
  (#set! injection.language "javascript"))
