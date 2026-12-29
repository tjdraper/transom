; Everything outside Twig's delimiters is one HTML file.
((content) @injection.content
  (#set! injection.language "html")
  (#set! injection.combined))
