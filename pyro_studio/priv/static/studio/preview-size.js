/*! Built from assets/studio/preview-size.ts by `mix assets.build`. Do not edit. */
const MARGIN = 16;
const MIN_HEIGHT = 48;
const MAX_HEIGHT = 4e3;
const FILL_HEIGHT = 480;
function fillsViewport(layer, viewportHeight) {
  return layer.height >= viewportHeight - 1;
}
function neededHeight(flowBottom, layers = [], viewportHeight = Infinity) {
  let needed = Math.ceil(flowBottom) + 4;
  for (const layer of layers) {
    const need = fillsViewport(layer, viewportHeight) ? FILL_HEIGHT : layer.centered ? layer.height + 2 * MARGIN : layer.bottom + MARGIN;
    if (need > needed) needed = Math.ceil(need);
  }
  return Math.min(MAX_HEIGHT, Math.max(MIN_HEIGHT, needed));
}
function isCentered(style) {
  return style.position === "fixed" && style.marginTop === style.marginBottom && style.top === style.bottom;
}
export {
  FILL_HEIGHT,
  MARGIN,
  MAX_HEIGHT,
  MIN_HEIGHT,
  fillsViewport,
  isCentered,
  neededHeight
};
