/*! Built from assets/studio/preview.ts by `mix assets.build`. Do not edit. */
(function() {
  "use strict";
  var root = document.documentElement;
  var errors = [];
  window.__pyroErrors = errors;
  function describe(value) {
    if (value instanceof Error) return value.stack || String(value);
    if (typeof value === "string") return value;
    try {
      return JSON.stringify(value);
    } catch (_e) {
      return String(value);
    }
  }
  function post(message) {
    if (window.parent && window.parent !== window) {
      message.component = root.getAttribute("data-pyro-component");
      message.story = root.getAttribute("data-pyro-story");
      message.cell = root.getAttribute("data-pyro-cell");
      window.parent.postMessage(message, location.origin);
    }
  }
  function report(text) {
    errors.push(text);
    post({ type: "pyro:console-error", message: text });
  }
  var original = console.error;
  console.error = function(...args) {
    report(args.map(describe).join(" "));
    return original.apply(console, args);
  };
  window.addEventListener("error", function(event) {
    var where = event.filename ? " (" + event.filename + ":" + event.lineno + ")" : "";
    report(describe(event.error || event.message) + where);
  });
  window.addEventListener("unhandledrejection", function(event) {
    report("Unhandled rejection: " + describe(event.reason));
  });
  window.__pyroPost = post;
})();
