/*! Built from assets/studio/force-states.ts by `mix assets.build`. Do not edit. */
const FORCE_ATTRIBUTE = "data-pyro-force";
const PSEUDO = /(?<!:is\()(?<!::part\([^()]*\)):(hover|active|focus-visible|focus-within|focus)(?![\w-])/g;
function forceSelector(selector) {
  return selector.replace(PSEUDO, (_m, name) => `:is(:${name}, [${FORCE_ATTRIBUTE}~="${name}"])`);
}
function forceStates(css) {
  const text = String(css);
  let out = "";
  let pieces = [];
  let code = "";
  let depth = 0;
  let i = 0;
  const flushCode = () => {
    if (code) pieces.push({ code: true, text: code });
    code = "";
  };
  const emit = (prelude) => {
    flushCode();
    const raw = pieces.map((p) => p.text).join("");
    if (prelude && !raw.trimStart().startsWith("@")) {
      out += pieces.map((p) => p.code ? forceSelector(p.text) : p.text).join("");
    } else {
      out += raw;
    }
    pieces = [];
  };
  while (i < text.length) {
    const c = text[i];
    if (c === "/" && text[i + 1] === "*") {
      const end = text.indexOf("*/", i + 2);
      const stop = end < 0 ? text.length : end + 2;
      flushCode();
      pieces.push({ code: false, text: text.slice(i, stop) });
      i = stop;
      continue;
    }
    if (c === '"' || c === "'") {
      let j = i + 1;
      while (j < text.length && text[j] !== c) j += text[j] === "\\" ? 2 : 1;
      flushCode();
      pieces.push({ code: false, text: text.slice(i, j + 1) });
      i = j + 1;
      continue;
    }
    if (c === "(") depth++;
    if (c === ")") depth = Math.max(0, depth - 1);
    if (depth === 0 && c === "{") {
      emit(true);
      out += c;
    } else if (depth === 0 && (c === ";" || c === "}")) {
      emit(false);
      out += c;
    } else {
      code += c;
    }
    i++;
  }
  emit(false);
  return out;
}
function forceTokens(state) {
  switch (String(state || "rest").replace("_", "-")) {
    case "hover":
      return { target: ["hover"], host: ["hover"] };
    case "active":
      return { target: ["hover", "active"], host: ["hover", "active"] };
    case "focus-visible":
      return { target: ["focus", "focus-visible"], host: ["focus-within"] };
    case "focus":
      return { target: ["focus"], host: ["focus-within"] };
    default:
      return { target: [], host: [] };
  }
}
const STATES = ["rest", "hover", "active", "focus", "focus_visible"];
export {
  FORCE_ATTRIBUTE,
  STATES,
  forceSelector,
  forceStates,
  forceTokens
};
