; Read together, so a closing tag finds its opening one.
((html_tag) @injection.content
  (#set! injection.language "html")
  (#set! injection.combined))
