import { describe, expect, it } from 'vitest';
import { applyChange, laneKeyOf, locate, moveCard, NIL, placeByRank, type Board, type BoardFields } from '../src/board';

const fields: BoardFields = { idOf: (row) => String(row.id), lane: 'stage', rank: 'rank' };
const card = (id: string, stage: string | null, rank: string | null) => ({ id, stage, rank });
const ids = (board: Board, lane: string) => board[lane].results.map((r) => r.id);

const board = (): Board => ({
  a: { results: [card('1', 'a', 'a0'), card('2', 'a', 'a1'), card('3', 'a', 'a2')], count: 3, hasMore: false },
  b: { results: [card('4', 'b', 'a0'), card('5', 'b', 'a5')], count: 7, hasMore: true },
});

describe('board', () => {
  it('the key of a lane value', () => {
    expect(laneKeyOf(null)).toBe(NIL);
    expect(laneKeyOf('fermenting')).toBe('fermenting');
  });

  it('a drop before a card of another lane: the lane value and the counts', () => {
    const next = moveCard(board(), '2', 'b', '5', 'before', 'b', fields);
    expect(ids(next, 'a')).toEqual(['1', '3']);
    expect(ids(next, 'b')).toEqual(['4', '2', '5']);
    expect(locate(next, '2', fields.idOf)?.row.stage).toBe('b');
    expect([next.a.count, next.b.count]).toEqual([2, 8]);
  });

  it('a drop in its own lane: the order, the counts stay', () => {
    const next = moveCard(board(), '1', 'a', '3', 'after', 'a', fields);
    expect(ids(next, 'a')).toEqual(['2', '3', '1']);
    expect(next.a.count).toBe(3);
  });

  it('the rank places a card; bytes order (uppercase before lowercase)', () => {
    const next = placeByRank(board(), 'a', card('9', 'a', 'a1V'), fields);
    expect(ids(next, 'a')).toEqual(['1', '2', '9', '3']);
    const upper = placeByRank(board(), 'a', card('8', 'a', 'Zz'), fields);
    expect(ids(upper, 'a')).toEqual(['8', '1', '2', '3']);
  });

  it('a card after the loaded cards of a lane with more is only counted', () => {
    const next = applyChange(board(), '2', 'a', 'b', card('2', 'b', 'z0'), fields);
    expect(ids(next, 'a')).toEqual(['1', '3']);
    expect(ids(next, 'b')).toEqual(['4', '5']);
    expect([next.a.count, next.b.count]).toEqual([2, 8]);
  });

  it('a change of a card in its lane: the counts stay; a card that left the board', () => {
    const moved = applyChange(board(), '3', 'a', 'a', card('3', 'a', 'Z'), fields);
    expect(ids(moved, 'a')).toEqual(['3', '1', '2']);
    expect(moved.a.count).toBe(3);
    const gone = applyChange(board(), '4', 'b', null, null, fields);
    expect(ids(gone, 'b')).toEqual(['5']);
    expect(gone.b.count).toBe(6);
  });
});
