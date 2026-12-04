// The HTML of the server for `innerHTML` (the preview of a Markdown input):
// an allowlist of tags and attributes; a script, a style, an event handler,
// and a `javascript:` link do not pass.

const allowed: Record<string, string[]> = {
  p: [],
  br: [],
  hr: [],
  h1: [],
  h2: [],
  h3: [],
  h4: [],
  h5: [],
  h6: [],
  strong: [],
  b: [],
  em: [],
  i: [],
  u: [],
  s: [],
  del: [],
  sub: [],
  sup: [],
  code: ['class'],
  pre: [],
  blockquote: [],
  ul: [],
  ol: ['start'],
  li: [],
  a: ['href', 'title'],
  img: ['src', 'alt', 'title'],
  table: [],
  thead: [],
  tbody: [],
  tr: [],
  th: ['align'],
  td: ['align'],
  span: [],
};

/** Dropped with their content; any other tag that is not allowed keeps its content. */
const dropped = new Set(['script', 'style', 'iframe', 'object', 'embed', 'template', 'svg', 'math', 'noscript', 'link', 'meta', 'base', 'form', 'textarea', 'select', 'button', 'input']);

const safeUrl = (url: string) => !/^\s*(javascript|vbscript|data):/i.test(url.replace(/[\u0000-\u001f]/g, ''));

/** The HTML with the allowed tags and attributes only. */
export function sanitizeHtml(html: string): string {
  const source = new DOMParser().parseFromString(html, 'text/html');
  const out = document.createElement('div');
  copy(source.body, out);
  return out.innerHTML;
}

function copy(from: Node, to: Element) {
  for (const child of Array.from(from.childNodes)) {
    if (child.nodeType === Node.TEXT_NODE) {
      to.appendChild(document.createTextNode(child.textContent ?? ''));
    } else if (child instanceof Element) {
      const tag = child.tagName.toLowerCase();
      if (dropped.has(tag)) continue;
      const attributes = allowed[tag];
      if (!attributes) {
        copy(child, to);
        continue;
      }
      const element = document.createElement(tag);
      for (const name of attributes) {
        const value = child.getAttribute(name);
        if (value === null || ((name === 'href' || name === 'src') && !safeUrl(value))) continue;
        element.setAttribute(name, value);
      }
      if (tag === 'a') element.setAttribute('rel', 'noopener noreferrer');
      copy(child, element);
      to.appendChild(element);
    }
  }
}
