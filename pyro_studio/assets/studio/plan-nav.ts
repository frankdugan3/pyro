// Question navigation in the plans reader (Alt+N and Alt+P). Pure, so
// test/js/plan-nav.test.mjs can run it without a browser.

/**
 * The index of the question to move to, or null when there is none in that
 * direction.
 *
 * `tops` are the questions' viewport tops, in document order; `current` is
 * the index of the question that holds the focus, or null; `dir` is 1 for
 * the next question and -1 for the previous one. Without a focused
 * question, the move is relative to `line`, the viewport top where a
 * question lands after a jump: the next question starts below it, the
 * previous one above it.
 */
export function questionStep(tops: number[], current: number | null, dir: 1 | -1, line = 0): number | null {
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
