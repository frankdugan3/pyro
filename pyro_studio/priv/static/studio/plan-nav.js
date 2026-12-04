function questionStep(tops, current, dir, line = 0) {
  if (current !== null) {
    const index = current + dir;
    return index >= 0 && index < tops.length ? index : null;
  }
  if (dir === 1) {
    const index = tops.findIndex((top) => top > line + 1);
    return index === -1 ? null : index;
  }
  for (let index = tops.length - 1; index >= 0; index--) {
    if (tops[index] < line - 1) return index;
  }
  return null;
}
export {
  questionStep
};
