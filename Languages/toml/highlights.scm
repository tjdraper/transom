[(bare_key) (quoted_key)] @property

; A table's name is a heading for what follows it, so it isn't colored as one more key.
(table [(bare_key) (quoted_key)] @type)
(table (dotted_key (_) @type))
(table (dotted_key (dotted_key (_) @type)))
(table (dotted_key (dotted_key (dotted_key (_) @type))))
(table_array_element [(bare_key) (quoted_key)] @type)
(table_array_element (dotted_key (_) @type))
(table_array_element (dotted_key (dotted_key (_) @type)))
(table_array_element (dotted_key (dotted_key (dotted_key (_) @type))))

(string) @string
(escape_sequence) @escape
[(integer) (float) (local_date) (local_date_time) (local_time) (offset_date_time)] @number
(boolean) @keyword
(comment) @comment

"=" @operator
["." "," "[" "]" "[[" "]]" "{" "}"] @punctuation
