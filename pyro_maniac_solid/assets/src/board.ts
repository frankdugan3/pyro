// The cards of a board, changed in place: the optimistic move of a card
// (a drag), and a realtime change (the change of the channel gives the lane
// and the rank). Each lane is the first page of its cards in the order of
// the rank; a card after the last loaded card of a lane with more is not on
// the screen (its lane counts it).

import type { Row } from './record';

/** The key of the lane without a value ("No lane"). */
export const NIL = '__nil__';

export interface LaneCards {
  results: Row[];
  count: number | null;
  hasMore: boolean;
}

export type Board = Record<string, LaneCards>;

/**
 * What a board that reads its lanes page by page (`perLane`) knows of a
 * lane, by its key: the count of its cards when it was read (`count`, null
 * when the action does not count), whether it has more, the cursor of its
 * next page, the ids of the cards that it read and the rank of the last.
 */
export interface LanePage {
  count: number | null;
  hasMore: boolean;
  nextPage: string | null;
  ids: string[];
  last: string | null;
}

/** The pages of the lanes of a board's read, by lane key (none: one read of every card). */
export type LanePages = Record<string, LanePage>;

/** The lane pages of a read's page, when it read its lanes page by page. */
export function lanePagesOf(page: unknown): LanePages | undefined {
  const lanes = (page as { lanes?: LanePages } | null | undefined)?.lanes;
  return lanes && typeof lanes === 'object' ? lanes : undefined;
}

/**
 * The cards of a lane that was read page by page, as it shows them: in a
 * lane with more, none after the last card that it read (they are counted,
 * not shown); its count is the count that it read, with the cards that came
 * and went since (a move, a change of another user).
 */
export function pagedLane(cards: Row[], page: LanePage, fields: BoardFields): LaneCards {
  const results = page.hasMore ? cards.filter((card) => !before(page.last, rankOf(card, fields.rank))) : cards;
  const read = new Set(page.ids);
  const gone = page.ids.length - cards.filter((card) => read.has(fields.idOf(card))).length;
  const came = cards.filter((card) => !read.has(fields.idOf(card))).length;
  return { results, count: page.count === null ? null : Math.max(0, page.count - gone + came), hasMore: page.hasMore };
}

export interface BoardFields {
  /** The id of a card. */
  idOf: (row: Row) => string;
  /** The client name of the lane attribute. */
  lane: string;
  /** The client name of the rank attribute. */
  rank: string;
}

/** The key of a lane value. */
export function laneKeyOf(value: unknown): string {
  return value === null || value === undefined ? NIL : String(value);
}

/** The lane and the card of an id, when the card is on the screen. */
export function locate(board: Board, id: string, idOf: (row: Row) => string): { lane: string; row: Row } | null {
  for (const [lane, data] of Object.entries(board)) {
    const row = data.results.find((r) => idOf(r) === id);
    if (row) return { lane, row };
  }
  return null;
}

const bump = (data: LaneCards, by: number): number | null => (data.count === null ? null : Math.max(0, data.count + by));

/** The board with a count of a lane changed. */
export function countBy(board: Board, lane: string, by: number): Board {
  const data = board[lane];
  if (!data || by === 0) return board;
  return { ...board, [lane]: { ...data, count: bump(data, by) } };
}

/** The board without a card (the count of its lane does not change). */
export function withoutCard(board: Board, id: string, idOf: (row: Row) => string): Board {
  const found = locate(board, id, idOf);
  if (!found) return board;
  const data = board[found.lane];
  return { ...board, [found.lane]: { ...data, results: data.results.filter((r) => idOf(r) !== id) } };
}

/** The board with a card in place of the card with its id (its lane and position stay). */
export function replaceCard(board: Board, row: Row, idOf: (row: Row) => string): Board {
  const id = idOf(row);
  const found = locate(board, id, idOf);
  if (!found) return board;
  const data = board[found.lane];
  return { ...board, [found.lane]: { ...data, results: data.results.map((r) => (idOf(r) === id ? row : r)) } };
}

const rankOf = (row: Row, rank: string): string | null => {
  const value = row[rank];
  return value === null || value === undefined ? null : String(value);
};

// The order of the read: the rank, ascending, its bytes (the column has
// `COLLATE "C"`), and no rank last.
const before = (a: string | null, b: string | null): boolean => (a === null ? false : b === null ? true : a < b);

/**
 * The board with a card at the place of its rank in a lane. After the last
 * loaded card of a lane with more, the card is not on the screen. The counts
 * do not change.
 */
export function placeByRank(board: Board, lane: string, row: Row, fields: BoardFields): Board {
  const data = board[lane];
  if (!data) return board;
  const rank = rankOf(row, fields.rank);
  const index = data.results.findIndex((r) => before(rank, rankOf(r, fields.rank)));
  if (index < 0 && data.hasMore) return board;
  const results = [...data.results];
  results.splice(index < 0 ? results.length : index, 0, row);
  return { ...board, [lane]: { ...data, results } };
}

/**
 * The optimistic move of a card (a drop): before or after a card of the
 * lane, or at its end. The card takes the new lane value; the counts of the
 * two lanes change.
 */
export function moveCard(
  board: Board,
  id: string,
  lane: string,
  target: string | null,
  position: 'before' | 'after' | 'last',
  laneValue: unknown,
  fields: BoardFields,
): Board {
  const found = locate(board, id, fields.idOf);
  if (!found || !board[lane]) return board;
  const row = { ...found.row, [fields.lane]: laneValue };
  let next = withoutCard(board, id, fields.idOf);
  if (found.lane !== lane) next = countBy(countBy(next, found.lane, -1), lane, 1);
  const results = [...next[lane].results];
  const at = target === null || position === 'last' ? -1 : results.findIndex((r) => fields.idOf(r) === target);
  results.splice(at < 0 ? results.length : position === 'after' ? at + 1 : at, 0, row);
  return { ...next, [lane]: { ...next[lane], results } };
}

/**
 * The lanes of a change (`wasIn`: the lane of the card before, `null` when
 * it was in none; `isIn`: its lane now, `null` when it is in none): the
 * board with the card at its new place and the counts. `row` is the card
 * now (`null` when it is not in the board).
 */
export function applyChange(board: Board, id: string, wasIn: string | null, isIn: string | null, row: Row | null, fields: BoardFields): Board {
  let next = withoutCard(board, id, fields.idOf);
  if (wasIn !== isIn) {
    if (wasIn !== null) next = countBy(next, wasIn, -1);
    if (isIn !== null) next = countBy(next, isIn, 1);
  }
  return row && isIn !== null ? placeByRank(next, isIn, row, fields) : next;
}
