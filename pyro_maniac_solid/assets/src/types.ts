// The types that several modules of the runtime share.

/** The data type of a field, for the formatting, the inputs, and the operators. */
export type DataType =
  | 'string'
  | 'integer'
  | 'float'
  | 'decimal'
  | 'boolean'
  | 'date'
  | 'time'
  | 'datetime'
  | 'naive_datetime'
  | 'uuid'
  | 'enum'
  | 'map'
  | 'array'
  | 'file'
  | 'atom'
  | 'relationship'
  // The meanings of ash_localize's types (`PyroManiac.Localize`).
  | 'unit'
  | 'percent'
  | 'rating'
  | 'territory'
  | 'currency_code'
  | 'locale'
  | 'timezone';

/** An option of an enum: its value and its label. */
export interface Option {
  value: unknown;
  label: string;
  description?: string | null;
}

/**
 * The fields of a read (client names), as AshTypescript takes them:
 * `["id", { recipe: ["name"] }]`, a calculation with arguments
 * (`{ cost: { args: { currency: "EUR" } } }`), or a relationship with its
 * own query (`{ qualityTests: { fields: ["id"], sort: "-testedAt", limit: 3 } }`).
 */
export type Selection = (string | { [field: string]: Selection | CalculationSelection | RelationshipSelection })[];

/** A calculation with arguments: its `args`, and the `fields` of a result that has fields. */
export interface CalculationSelection {
  args: Record<string, unknown>;
  fields?: Selection;
}

/**
 * A relationship with its own query: the `fields` of its records, and
 * their filter, sort (`"-testedAt"`), limit and offset, or a page; `args`
 * are the arguments of the relationship's read action.
 */
export interface RelationshipSelection {
  fields: Selection;
  filter?: Record<string, unknown>;
  sort?: string;
  limit?: number;
  offset?: number;
  page?: { limit?: number; offset?: number; count?: boolean };
  args?: Record<string, unknown>;
}
