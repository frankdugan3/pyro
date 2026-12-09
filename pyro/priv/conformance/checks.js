// The conformance checks of Pyro, on a rendered component: the same in
// every target and every DOM (a browser, happy-dom). `failures` runs the
// checks of a story or an expectation (`stories.json`: `expect`,
// `expectations[].checks`) and returns the messages of the ones that fail.
// `normalize` gives the tree that two targets must share for one story.

const part = (name) => `[data-part~="${name}"]`;
const text = (el) => (el ? el.textContent.replace(/\s+/g, " ").trim() : "");
const value = (v) => (v === true ? "" : String(v));
// A `style` is a list of declarations: a DOM writes `a: 1;`, HEEx `a: 1`.
const css = (s) => s.split(";").map((d) => d.trim()).filter(Boolean).join("; ");
const attr = (el, name) => {
  const v = el.getAttribute(name);
  return name === "style" && v !== null ? css(v) : v;
};
const want = (name, v) => (name === "style" ? css(value(v)) : value(v));

/** The failed checks, as messages. `root` is the component's root element. */
export function failures(root, checks, rootClass) {
  const out = [];
  if (!root) return ["nothing is rendered"];
  if (rootClass && !root.classList.contains(rootClass)) out.push(`the root has no class ${rootClass}`);
  const find = (sel) => (root.matches(sel) ? root : root.querySelector(sel));

  for (const c of checks) {
    switch (c.kind) {
      case "root":
        if (c.tag && root.localName !== c.tag) out.push(`the root is <${root.localName}>, not <${c.tag}>`);
        for (const [name, v] of Object.entries(c.attrs || {})) {
          const got = attr(root, name);
          if (got !== want(name, v)) out.push(`the root's ${name} is ${JSON.stringify(got)}, not ${JSON.stringify(want(name, v))}`);
        }
        break;
      case "attr":
        if (attr(root, c.name) !== want(c.name, c.value)) out.push(`the root's ${c.name} is ${JSON.stringify(attr(root, c.name))}`);
        break;
      case "no_attr":
        if (root.hasAttribute(c.name)) out.push(`the root has ${c.name}`);
        break;
      case "part":
        if (!find(part(c.name))) out.push(`no part ${c.name}`);
        break;
      case "no_part":
        if (find(part(c.name))) out.push(`the part ${c.name} is rendered`);
        break;
      case "text": {
        const got = text(find(part(c.name)));
        if (got !== c.value) out.push(`the text of ${c.name} is ${JSON.stringify(got)}, not ${JSON.stringify(c.value)}`);
        break;
      }
      case "component":
        if (!root.querySelector(`.${c.component}`)) out.push(`${c.component} is not rendered`);
        break;
      case "no_component":
        if (root.querySelector(`.${c.component}`)) out.push(`${c.component} is rendered`);
        break;
      default:
        out.push(`unknown check ${c.kind}`);
    }
  }
  return out;
}

// What a target may render differently, and what it may not.
const KEEP = /^(data-|aria-|role$|tabindex$|disabled$|hidden$|inert$|href$|type$|name$|value$|title$|for$|id$|class$)/;
// LiveView's hook reads its props and events from `data-props` and
// `data-on-<event>`, the focus after an emit from `data-then-focus` and
// the server-computed parts of an emit's detail from `data-args` (and of
// a key's from `data-keys-args`, of a state's attribute in a loop from
// `data-state-args`), `zoned`'s zone from `data-page-zone`, the
// messages that it reads from `data-messages`, and a controller's page
// format (its locale, zone and hour cycle) from `data-format`; Solid has
// them in its closure.
const SKIP = /^(data-phx|phx-|data-props$|data-on-|data-then-focus$|data-args$|data-keys-args$|data-state-args$|data-page-zone$|data-messages$|data-format$)/;
const REFS = ["for", "aria-controls", "aria-describedby", "aria-labelledby", "aria-owns", "aria-activedescendant", "popovertarget"];

/**
 * The tree of a rendered component that every target must render the same:
 * elements and their attributes (ids as references), and text with
 * whitespace collapsed. Comments, framework attributes and empty text go.
 */
export function normalize(root) {
  const ids = new Map();
  const ref = (id) => {
    if (!ids.has(id)) ids.set(id, `#${ids.size + 1}`);
    return ids.get(id);
  };

  const walk = (node) => {
    if (node.nodeType === 3) {
      const t = node.textContent.replace(/\s+/g, " ");
      return t.trim() === "" ? null : t;
    }
    if (node.nodeType !== 1) return null;
    const attrs = {};
    // By name: the targets may write the attributes in another order, and
    // the order numbers the ids.
    for (const a of Array.from(node.attributes).sort((x, y) => (x.name < y.name ? -1 : x.name > y.name ? 1 : 0))) {
      if (SKIP.test(a.name) || !KEEP.test(a.name)) continue;
      if (a.name === "id") attrs.id = ref(a.value);
      else if (REFS.includes(a.name)) attrs[a.name] = a.value.split(/\s+/).map(ref).join(" ");
      // A radio's group name, which a component derives from its id so that
      // two instances are two groups, is a reference as an id is.
      else if (a.name === "name" && node.localName === "input" && node.type === "radio") attrs.name = ref(`name:${a.value}`);
      // A link to an element of the page (a skip link) refers to its id.
      else if (a.name === "href" && /^#./.test(a.value)) attrs.href = ref(a.value.slice(1));
      else if (a.name === "style") attrs.style = css(a.value);
      else if (a.name === "class") attrs.class = a.value.split(/\s+/).filter((c) => c.startsWith("pyro-")).sort().join(" ");
      // Whitespace collapses as in text: CLDR and `Intl` may differ in the
      // space they put in a formatted value (U+202F before "AM").
      else attrs[a.name] = a.value.replace(/\s+/g, " ");
    }
    // A field's value is its property: LiveView writes the attribute, Solid
    // sets the property (a controlled value).
    const field =
      node.localName === "textarea" ||
      node.localName === "select" ||
      (node.localName === "input" && !/^(checkbox|radio|hidden|submit|reset|button|image)$/.test(node.type));
    if (field) attrs.value = node.value;
    const children = [];
    // A textarea's text is its value.
    for (const child of node.localName === "textarea" ? [] : Array.from(node.childNodes)) {
      const n = walk(child);
      if (n === null) continue;
      if (typeof n === "string" && typeof children[children.length - 1] === "string") children[children.length - 1] += n;
      else children.push(n);
    }
    const sorted = Object.fromEntries(Object.entries(attrs).sort(([a], [b]) => (a < b ? -1 : 1)));
    return { tag: node.localName, attrs: sorted, children: children.map((c) => (typeof c === "string" ? c.trim() : c)).filter((c) => c !== "") };
  };

  return walk(root);
}
