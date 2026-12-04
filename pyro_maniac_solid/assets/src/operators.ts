// The operators of a filter on a field, by its data type, with plain labels
// (the table of the Filters And Sorts guide). A label is a string of the
// runtime (`messages.json`), in the locale of the `Translate` given.

import type { FilterOperator } from './components';
import { fill, messageTexts, type MessageKey, type Translate } from './messages';
import type { DataType } from './types';

export interface OperatorDef extends FilterOperator {
  /** The operator of the Ash filter input. */
  ash: string;
  /** The `not` around the predicate. */
  negated?: boolean;
}

type Op = Omit<OperatorDef, 'label'> & { key: MessageKey };

const op = (id: string, key: MessageKey, ash: string, extra: Partial<OperatorDef> = {}): Op => ({ id, key, ash, ...extra });

const isNil = [op('is_nil', 'opIsEmpty', 'is_nil', { valueless: true }), op('not_nil', 'opIsNotEmpty', 'is_nil', { valueless: true, negated: true })];

const text = [
  op('contains', 'opContains', 'contains'),
  op('not_contains', 'opNotContains', 'contains', { negated: true }),
  op('eq', 'opIs', 'eq'),
  op('not_eq', 'opIsNot', 'not_eq'),
  op('in', 'opIsAnyOf', 'in', { multiple: true }),
  op('starts_with', 'opStartsWith', 'string_starts_with'),
  op('ends_with', 'opEndsWith', 'string_ends_with'),
];

const numeric = [
  op('eq', 'opIs', 'eq'),
  op('not_eq', 'opIsNot', 'not_eq'),
  op('less_than', 'opLessThan', 'less_than'),
  op('greater_than', 'opGreaterThan', 'greater_than'),
  op('less_than_or_equal', 'opAtMost', 'less_than_or_equal'),
  op('greater_than_or_equal', 'opAtLeast', 'greater_than_or_equal'),
];

const dates = [
  op('eq', 'opIs', 'eq'),
  op('less_than', 'opBefore', 'less_than'),
  op('greater_than', 'opAfter', 'greater_than'),
  op('less_than_or_equal', 'opOnOrBefore', 'less_than_or_equal'),
  op('greater_than_or_equal', 'opOnOrAfter', 'greater_than_or_equal'),
];

const choice = [op('eq', 'opIs', 'eq'), op('not_eq', 'opIsNot', 'not_eq'), op('in', 'opIsAnyOf', 'in', { multiple: true })];

function opsFor(type: DataType | string | null | undefined, allowNil: boolean): Op[] {
  const nil = allowNil ? isNil : [];
  switch (type) {
    case 'string':
    case 'atom':
      return [...text, ...nil];
    case 'integer':
    case 'float':
    case 'decimal':
      return [...numeric, ...nil];
    case 'date':
    case 'datetime':
    case 'naive_datetime':
    case 'time':
      return [...dates, ...nil];
    case 'boolean':
      return [op('eq', 'opIs', 'eq'), ...nil];
    case 'enum':
      return [...choice, ...nil];
    case 'relationship':
    case 'uuid':
      return [op('eq', 'opIs', 'eq'), op('in', 'opIsAnyOf', 'in', { multiple: true }), ...nil];
    case 'array':
      return [op('has', 'opHas', 'has'), ...nil];
    default:
      return [];
  }
}

/**
 * The operators of a data type; `[]` for a type that is not offered (a map,
 * a file). The labels are translated by `t` (English by default).
 */
export function operatorsFor(type: DataType | string | null | undefined, allowNil = true, t: Translate = fill): OperatorDef[] {
  return opsFor(type, allowNil).map(({ key, ...rest }) => ({ ...rest, label: t(messageTexts[key]) }));
}

/** The operator of a predicate: from its Ash operator and its `not`. */
export function operatorOf(type: DataType | string | null | undefined, ash: string, negated: boolean, t: Translate = fill): OperatorDef | undefined {
  const all = operatorsFor(type, true, t);
  return all.find((o) => o.ash === ash && Boolean(o.negated) === negated) ?? all.find((o) => o.ash === ash);
}

/** The Ash value of an operator: `is_nil` takes `true`. */
export function ashValue(operator: OperatorDef, value: unknown): unknown {
  if (operator.ash === 'is_nil') return true;
  return value;
}
