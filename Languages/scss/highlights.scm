; include ../css/common.scm

; What Less's parser has no such nodes for.
(js_comment) @comment
"@keyframes" @keyword
[(from) (to)] @keyword
(attribute_flag) @keyword

(variable) @variable
((property_name) @variable
  (#match? @variable "^([A-Za-z_]+\\.)?\\$"))

; Modules

(module) @namespace
(as_clause [(identifier) (plain_value)] @namespace)
(visibility_parameters (identifier) @function)
(map_value key: (plain_value) @property)
[(default) (global) (optional)] @keyword
(suffixed_selector) @type

(mixin_statement name: (identifier) @function)
(function_statement name: (identifier) @function)
(include_statement (identifier) @function)
(parameter (variable) @parameter)
(argument name: (variable) @parameter)

((plain_value) @keyword
  (#any-of? @keyword "true" "false" "null"))

[
  "@at-root" "@debug" "@each" "@else" "@error" "@extend" "@for" "@forward" "@function" "@if" "@include" "@mixin"
  "@return" "@use" "@warn" "@while" "@content" "as" "from" "hide" "if" "in" "show" "through" "to" "using" "with"
] @keyword

["==" "!=" "%" "..."] @operator
(interpolation ["#{" "}"] @punctuation)

; Over the operator that `%` is elsewhere.
(placeholder ["%" (identifier)] @type)
