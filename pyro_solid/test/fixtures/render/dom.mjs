// Preloaded with --import: the globals of happy-dom's window.
import { Window } from "happy-dom";

const window = new Window({ url: "http://localhost/" });

for (const key of Object.getOwnPropertyNames(window)) {
  if (key.startsWith("_") || (key in globalThis && !/^[A-Z]/.test(key))) continue;
  try {
    globalThis[key] = window[key];
  } catch {}
}

globalThis.window = window;
globalThis.document = window.document;

// happy-dom drops a number 0 given to `textContent` or `data`; browsers
// write "0". Solid's `insert` sets them to a number, so the tests coerce
// the value as a browser does, on every prototype that defines them.
for (const name of ["Node", "Element", "HTMLElement", "CharacterData", "Text"]) {
  const proto = window[name] && window[name].prototype;
  if (!proto) continue;
  for (const property of ["textContent", "data", "nodeValue"]) {
    const desc = Object.getOwnPropertyDescriptor(proto, property);
    if (!desc || !desc.set) continue;
    Object.defineProperty(proto, property, {
      ...desc,
      set(value) {
        desc.set.call(this, value === null || value === undefined ? "" : String(value));
      }
    });
  }
}
