(tag_name) @tag
(erroneous_end_tag_name) @tag
(doctype) @keyword
(attribute_name) @attribute
[(attribute_value) (quoted_attribute_value)] @string
(entity) @escape
(comment) @comment

["<" ">" "</" "/>" "<!"] @punctuation
"=" @operator
(doctype [">" "<!"] @punctuation)
