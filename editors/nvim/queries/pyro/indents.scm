; Only elements that close indent their content; a void element is a lone
; start tag.
(element
  (start_tag)
  (end_tag)) @indent.begin

(end_tag) @indent.branch @indent.dedent

(element
  (self_closing_tag)) @indent.auto
