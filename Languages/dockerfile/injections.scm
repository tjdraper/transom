; The lines a backslash joins are one command to the shell. One that only opens a heredoc isn't a command yet.
((shell_command) @injection.content
  (#not-match? @injection.content "^<<")
  (#set! injection.language "bash")
  (#set! injection.include-children))

; The newlines are taken too, or the shell would read the lines as one.
(run_instruction
  (heredoc_block [(heredoc_line) "\n"]+ @injection.content)
  (#set! injection.language "bash")
  (#set! injection.include-children))
