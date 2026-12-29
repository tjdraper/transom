; <<SQL. The text between two expansions is a child of the body, and has to be added back.
(heredoc_redirect
  (heredoc_start) @injection.language
  (heredoc_body [(heredoc_content) @injection.content _]*) @injection.content)
