/*! Built from assets/studio/preview-size.ts by `mix assets.build`. Do not edit. */

// How tall a preview iframe must be to show everything in it.
//
// Content in normal flow needs its bottom edge. Content in the top layer
// (open popovers and dialogs) does not take part in flow, so the page height
// does not count it. A centered top-layer box (position: fixed with auto
// margins, the default for popovers and modal dialogs) moves when the frame
// grows, so it needs only its own height plus a margin; using its bottom edge
// would make the frame grow forever. An anchored box keeps its place, so it
// needs its bottom edge.
//
// A box that fills the viewport (a sheet with `block-size: 100dvh`, a dialog
// on a narrow screen) grows with the frame, so its own height would make the
// frame grow forever too. It needs FILL_HEIGHT, a fixed height that shows it.

export const MARGIN = 16;
export const MIN_HEIGHT = 48;
export const MAX_HEIGHT = 4000;
export const FILL_HEIGHT = 480;

/** An open top-layer box. */
export interface Layer {
  bottom: number;
  height: number;
  centered: boolean;
}

/** True when the box is as tall as the viewport, so its height follows the frame. */
export function fillsViewport(layer: Layer, viewportHeight: number): boolean {
  return layer.height >= viewportHeight - 1;
}

/**
 * flowBottom: the bottom edge of the preview content, in document pixels.
 * layers: [{ bottom, height, centered }] for each open top-layer box.
 * viewportHeight: the height of the frame's viewport (`innerHeight`).
 */
export function neededHeight(
  flowBottom: number,
  layers: readonly Layer[] = [],
  viewportHeight: number = Infinity,
): number {
  let needed = Math.ceil(flowBottom) + 4;

  for (const layer of layers) {
    const need = fillsViewport(layer, viewportHeight)
      ? FILL_HEIGHT
      : layer.centered
        ? layer.height + 2 * MARGIN
        : layer.bottom + MARGIN;
    if (need > needed) needed = Math.ceil(need);
  }

  return Math.min(MAX_HEIGHT, Math.max(MIN_HEIGHT, needed));
}

/** True when the box is centered by the browser in the viewport. */
export function isCentered(
  style: Pick<CSSStyleDeclaration, "position" | "marginTop" | "marginBottom" | "top" | "bottom">,
): boolean {
  return style.position === "fixed" && style.marginTop === style.marginBottom && style.top === style.bottom;
}
