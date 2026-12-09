// `render` of @solidjs/testing-library inside the Pyro locale provider (the
// messages of the components). The tests use English unless they pass a
// wrapper.
import { render as base } from '@solidjs/testing-library';
import { LocaleProvider } from '@pyro/solid';
import type { JSX } from '@solidjs/web';

export * from '@solidjs/testing-library';

type Options = Parameters<typeof base>[1];

export function render(ui: () => JSX.Element, options: Options = {}): ReturnType<typeof base> {
  const wrapper =
    (options as { wrapper?: unknown }).wrapper ??
    ((props: { children?: JSX.Element }) => <LocaleProvider locale="en">{props.children}</LocaleProvider>);
  return base(ui, { ...options, wrapper } as Options);
}

/**
 * The text of a node as a reader sees it: runs of whitespace as one space,
 * trimmed. The components keep HTML's whitespace between inline elements
 * (in Solid as in LiveView), so a test compares this, not `textContent`.
 */
export function text(node: Node | null | undefined): string {
  return (node?.textContent ?? '').replace(/\s+/g, ' ').trim();
}
