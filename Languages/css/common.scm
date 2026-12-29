; What CSS and the languages built on it have in common.

(comment) @comment

; Marks

["~" ">" "+" "-" "*" "/" "=" "<" "<=" ">" ">=" "^=" "|=" "~=" "$=" "*=" "|"] @operator
["," ":" "::" ";" "." "{" "}" "(" ")" "[" "]"] @punctuation
(id_selector "#" @punctuation)

; Selectors, over the marks, since some of them are one.

[(tag_name) (nesting_selector) (universal_selector)] @tag
[(class_name) (id_name)] @type
(pseudo_class_selector (class_name) @attribute)
(pseudo_element_selector "::" . (tag_name) @attribute)
(attribute_name) @attribute
(namespace_name) @namespace

; At-rules

["@media" "@import" "@charset" "@namespace" "@supports" (at_keyword)] @keyword
["and" "or" "not" "only"] @keyword
(keyframes_name) @constant
(keyword_query) @constant
((keyword_query) @variable
  (#match? @variable "^--"))
(feature_name) @property
(selector_query "selector" @function)

; Declarations

(property_name) @property
((property_name) @variable
  (#match? @variable "^--"))
(important) @keyword

; Values

(plain_value) @constant
((plain_value) @variable
  (#match? @variable "^--"))
(attribute_selector (plain_value) @string)
(function_name) @function
((call_expression
  (function_name) @_name
  (arguments (plain_value) @string))
  (#any-of? @_name "url" "url("))
(string_value) @string
[(integer_value) (float_value) (color_value)] @number
(color_value "#" @number)

; The An+B of :nth-child().
((plain_value) @number
  (#match? @number "^[-+]?[0-9]*n([-+][0-9]+)?$"))
((pseudo_class_selector
  (arguments (tag_name) @constant))
  (#any-of? @constant "even" "odd"))

; A unit and line height written as `12px/1.5`, and a unicode range, which the parser reads as words.
((plain_value) @number
  (#match? @number "^([a-z]+/[0-9.]|[Uu]\\+)"))
