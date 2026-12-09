;; extends

; The `~PYRO` sigil holds a Pyro template.
(sigil
  (sigil_name) @_sigil_name
  (quoted_content) @injection.content
  (#eq? @_sigil_name "PYRO")
  (#set! injection.language "pyro"))
