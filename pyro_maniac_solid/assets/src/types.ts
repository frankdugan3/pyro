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

/** The fields of a read (client names): `["id", {recipe: ["name"]}]`. */
export type Selection = (string | Record<string, Selection>)[];
