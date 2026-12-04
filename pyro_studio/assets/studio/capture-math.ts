/*! Built from assets/studio/capture-math.ts by `mix assets.build`. Do not edit. */

// Crop-rectangle math for Pyro Studio captures. Pure functions, no DOM.
//
// Rectangles are { x, y, width, height } in CSS pixels unless noted.

/** A rectangle. */
export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** A width and a height. */
export interface Size {
  width: number;
  height: number;
}

/** An iframe's `getBoundingClientRect()` position plus its border and viewport size. */
export interface FrameBox {
  x: number;
  y: number;
  clientLeft?: number;
  clientTop?: number;
  clientWidth?: number;
  clientHeight?: number;
}

/** A source rectangle in video-frame pixels. */
export interface SourceRect {
  sx: number;
  sy: number;
  sw: number;
  sh: number;
  scaleX: number;
  scaleY: number;
  clipped: boolean;
}

export type CropMethod = "element" | "region" | "canvas";

/** The crop methods in order of preference. */
export const CROP_METHODS: CropMethod[] = ["element", "region", "canvas"];

/** The features that decide the crop method. */
export interface CropFeatures {
  restrictionTarget?: boolean;
  restrictTo?: boolean;
  cropTarget?: boolean;
  cropTo?: boolean;
}

/**
 * Picks the crop method from feature flags:
 * Element Capture (`RestrictionTarget` + `track.restrictTo`), then
 * Region Capture (`CropTarget` + `track.cropTo`), then a canvas crop of the full tab.
 */
export function pickCropMethod({
  restrictionTarget = false,
  restrictTo = false,
  cropTarget = false,
  cropTo = false,
}: CropFeatures = {}): CropMethod {
  if (restrictionTarget && restrictTo) return "element";
  if (cropTarget && cropTo) return "region";
  return "canvas";
}

/** Grows a rectangle by `padding` on every side and clamps it to `bounds`. */
export function padRect(rect: Rect, padding = 0, bounds: Rect | null = null): Rect {
  let x = rect.x - padding;
  let y = rect.y - padding;
  let right = rect.x + rect.width + padding;
  let bottom = rect.y + rect.height + padding;

  if (bounds) {
    x = Math.max(x, bounds.x);
    y = Math.max(y, bounds.y);
    right = Math.min(right, bounds.x + bounds.width);
    bottom = Math.min(bottom, bounds.y + bounds.height);
  }

  return { x, y, width: Math.max(0, right - x), height: Math.max(0, bottom - y) };
}

/**
 * Converts a rectangle in an iframe's viewport to page coordinates.
 * `frameBox` is the iframe's `getBoundingClientRect()` plus its `clientLeft`/`clientTop` border.
 */
export function toPageRect(rect: Rect, frameBox: FrameBox): Rect {
  return {
    x: rect.x + frameBox.x + (frameBox.clientLeft || 0),
    y: rect.y + frameBox.y + (frameBox.clientTop || 0),
    width: rect.width,
    height: rect.height,
  };
}

/**
 * The page rectangle to crop for an annotation: the selection in the preview
 * iframe's viewport, grown by `padding` but kept inside the iframe, translated to
 * page coordinates. `frameBox` is the iframe's `getBoundingClientRect()` plus its
 * `clientLeft`/`clientTop` border and `clientWidth`/`clientHeight` viewport size.
 */
export function annotationCrop(rect: Rect, frameBox: FrameBox, padding = 8): Rect {
  const inner =
    frameBox.clientWidth! > 0 && frameBox.clientHeight! > 0
      ? { x: 0, y: 0, width: frameBox.clientWidth!, height: frameBox.clientHeight! }
      : null;
  return toPageRect(padRect(rect, padding, inner), frameBox);
}

/**
 * Maps a page rectangle to a source rectangle in video-frame pixels.
 *
 * `origin` is the page rectangle that the frame shows: the stage element for
 * element and region capture, or the viewport `{x: 0, y: 0, width: innerWidth,
 * height: innerHeight}` for a full-tab frame. `frame` is `{ width, height }` in pixels.
 * Edges round outwards and the result is clamped to the frame.
 * Returns `{ sx, sy, sw, sh, scaleX, scaleY, clipped }`.
 */
export function sourceRect(target: Rect, origin: Rect, frame: Size): SourceRect {
  const scaleX = frame.width / origin.width;
  const scaleY = frame.height / origin.height;

  const left = (target.x - origin.x) * scaleX;
  const top = (target.y - origin.y) * scaleY;
  const right = (target.x + target.width - origin.x) * scaleX;
  const bottom = (target.y + target.height - origin.y) * scaleY;

  const sx = clamp(Math.floor(left + 1e-6), 0, frame.width);
  const sy = clamp(Math.floor(top + 1e-6), 0, frame.height);
  const ex = clamp(Math.ceil(right - 1e-6), 0, frame.width);
  const ey = clamp(Math.ceil(bottom - 1e-6), 0, frame.height);

  const clipped = left < -0.5 || top < -0.5 || right > frame.width + 0.5 || bottom > frame.height + 0.5;

  return { sx, sy, sw: Math.max(0, ex - sx), sh: Math.max(0, ey - sy), scaleX, scaleY, clipped };
}

/**
 * The output size of a crop. "native" keeps the frame pixels. "1x" (the default)
 * downscales to CSS pixels, which undoes the device pixel ratio and any capture scaling.
 */
export function outputSize(source: SourceRect, scale: "native" | "1x" = "1x"): Size {
  if (scale === "native") return { width: source.sw, height: source.sh };
  return {
    width: Math.max(1, Math.round(source.sw / source.scaleX)),
    height: Math.max(1, Math.round(source.sh / source.scaleY)),
  };
}

/**
 * True when a full-tab frame has the aspect ratio of this tab's viewport, so it is
 * very likely this tab and not another surface. `tolerance` is relative.
 */
export function looksLikeViewport(frame: Size, viewport: Size, tolerance = 0.03): boolean {
  if (!frame.width || !frame.height || !viewport.width || !viewport.height) return false;
  const a = frame.width / frame.height;
  const b = viewport.width / viewport.height;
  return Math.abs(a - b) / b <= tolerance;
}

const clamp = (v: number, lo: number, hi: number): number => Math.min(Math.max(v, lo), hi);
