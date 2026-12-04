/*! Built from assets/studio/force-states.ts by `mix assets.build`. Do not edit. */

// Forced interaction states for Pyro Studio previews. Pure functions, no DOM.
//
// Studio sets `PyroElement.styleTransform = forceStates` before the elements load.
// Every user-action pseudo-class in a selector gets an attribute alternative:
//
//   [part~="base"]:hover   ->   [part~="base"]:is(:hover, [data-pyro-force~="hover"])
//
// Setting `data-pyro-force="hover"` on the part (or on the host for `:host(:hover)`)
// then shows the hover style without a pointer. Without the attribute nothing changes.

export const FORCE_ATTRIBUTE = "data-pyro-force";

const PSEUDO = /(?<!:is\()(?<!::part\([^()]*\)):(hover|active|focus-visible|focus-within|focus)(?![\w-])/g;

/** Rewrites the pseudo-classes in one selector prelude. */
export function forceSelector(selector: string): string {
  return selector.replace(PSEUDO, (_m, name: string) => `:is(:${name}, [${FORCE_ATTRIBUTE}~="${name}"])`);
}

interface Piece {
  code: boolean;
  text: string;
}

/**
 * Rewrites every style-rule selector of a stylesheet. Declarations, comments,
 * strings and at-rule preludes (`@media (hover: hover)`) are left alone.
 * The transform is idempotent.
 */
export function forceStates(css: unknown): string {
  const text = String(css);
  let out = "";
  let pieces: Piece[] = [];
  let code = "";
  let depth = 0;
  let i = 0;

  const flushCode = (): void => {
    if (code) pieces.push({ code: true, text: code });
    code = "";
  };

  const emit = (prelude: boolean): void => {
    flushCode();
    const raw = pieces.map((p) => p.text).join("");
    if (prelude && !raw.trimStart().startsWith("@")) {
      out += pieces.map((p) => (p.code ? forceSelector(p.text) : p.text)).join("");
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

/** The `data-pyro-force` tokens of a state, for the target element and for the host. */
export interface ForceTokens {
  target: string[];
  host: string[];
}

/**
 * The `data-pyro-force` tokens for a story state, for the target element and for the host.
 * Active implies hover, and focus-visible implies focus, as with a real pointer and keyboard.
 */
export function forceTokens(state: unknown): ForceTokens {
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

/** The story states that `forceTokens` knows. */
export const STATES = ["rest", "hover", "active", "focus", "focus_visible"];
