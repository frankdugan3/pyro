/*! Built from assets/studio/preview.ts by `mix assets.build`. Do not edit. */

// Pyro Studio preview reporter. Loaded as a classic script before the elements,
// so it sees every error raised while they define and render.
// Readiness, forced states and captures live in preview-client.js.
//
// A classic script, not a module: it has no imports or exports, and its
// names stay inside the function.
(function () {
  "use strict";

  var root = document.documentElement;
  var errors: string[] = [];
  window.__pyroErrors = errors;

  function describe(value: unknown): string {
    if (value instanceof Error) return value.stack || String(value);
    if (typeof value === "string") return value;
    try { return JSON.stringify(value); } catch (_e) { return String(value); }
  }

  function post(message: Record<string, unknown>): void {
    if (window.parent && window.parent !== window) {
      message.component = root.getAttribute("data-pyro-component");
      message.story = root.getAttribute("data-pyro-story");
      message.cell = root.getAttribute("data-pyro-cell");
      window.parent.postMessage(message, location.origin);
    }
  }

  function report(text: string): void {
    errors.push(text);
    post({ type: "pyro:console-error", message: text });
  }

  var original = console.error;
  console.error = function (...args: unknown[]) {
    report(args.map(describe).join(" "));
    return original.apply(console, args);
  };

  window.addEventListener("error", function (event) {
    var where = event.filename ? " (" + event.filename + ":" + event.lineno + ")" : "";
    report(describe(event.error || event.message) + where);
  });

  window.addEventListener("unhandledrejection", function (event) {
    report("Unhandled rejection: " + describe(event.reason));
  });

  window.__pyroPost = post;
})();
