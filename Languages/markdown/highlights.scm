[(atx_heading) (setext_heading)] @heading
; Its `+++` lines aren't TOML, and show as marks around it.
(plus_metadata) @punctuation
[(fenced_code_block) (indented_code_block)] @code
(info_string) @annotation

(link_label) @namespace
(link_destination) @link
(link_title) @string
(link_reference_definition ":" @punctuation)
(link_label ["[" "]"] @punctuation)

[(backslash_escape) (entity_reference) (numeric_character_reference)] @escape

[
  (atx_h1_marker) (atx_h2_marker) (atx_h3_marker) (atx_h4_marker) (atx_h5_marker) (atx_h6_marker)
  (setext_h1_underline) (setext_h2_underline)
  (list_marker_minus) (list_marker_plus) (list_marker_star) (list_marker_dot) (list_marker_parenthesis)
  (task_list_marker_checked) (task_list_marker_unchecked)
  (block_quote_marker) (thematic_break) (fenced_code_block_delimiter) (pipe_table_delimiter_row)
] @punctuation
(pipe_table_header "|" @punctuation)
(pipe_table_row "|" @punctuation)

; In a quote, a line's start holds its `>`. In a list it's only indentation.
((block_continuation) @punctuation
  (#match? @punctuation ">"))
