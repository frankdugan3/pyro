/*! Built from assets/studio/capture-math.ts by `mix assets.build`. Do not edit. */
const CROP_METHODS = ["element", "region", "canvas"];
function pickCropMethod({
  restrictionTarget = false,
  restrictTo = false,
  cropTarget = false,
  cropTo = false
} = {}) {
  if (restrictionTarget && restrictTo) return "element";
  if (cropTarget && cropTo) return "region";
  return "canvas";
}
function padRect(rect, padding = 0, bounds = null) {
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
function toPageRect(rect, frameBox) {
  return {
    x: rect.x + frameBox.x + (frameBox.clientLeft || 0),
    y: rect.y + frameBox.y + (frameBox.clientTop || 0),
    width: rect.width,
    height: rect.height
  };
}
function annotationCrop(rect, frameBox, padding = 8) {
  const inner = frameBox.clientWidth > 0 && frameBox.clientHeight > 0 ? { x: 0, y: 0, width: frameBox.clientWidth, height: frameBox.clientHeight } : null;
  return toPageRect(padRect(rect, padding, inner), frameBox);
}
function sourceRect(target, origin, frame) {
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
function outputSize(source, scale = "1x") {
  if (scale === "native") return { width: source.sw, height: source.sh };
  return {
    width: Math.max(1, Math.round(source.sw / source.scaleX)),
    height: Math.max(1, Math.round(source.sh / source.scaleY))
  };
}
function looksLikeViewport(frame, viewport, tolerance = 0.03) {
  if (!frame.width || !frame.height || !viewport.width || !viewport.height) return false;
  const a = frame.width / frame.height;
  const b = viewport.width / viewport.height;
  return Math.abs(a - b) / b <= tolerance;
}
const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
export {
  CROP_METHODS,
  annotationCrop,
  looksLikeViewport,
  outputSize,
  padRect,
  pickCropMethod,
  sourceRect,
  toPageRect
};
