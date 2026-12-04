// The decoration of the contract (a name of the DSL, such as "success") as
// the `variant` of the status concept of a Pyro component.

import type { Decoration } from '../components';

export type Variant = 'neutral' | 'primary' | 'info' | 'success' | 'warning' | 'danger';

const VARIANTS: Record<string, Variant> = {
  neutral: 'neutral',
  primary: 'primary',
  info: 'info',
  success: 'success',
  warning: 'warning',
  danger: 'danger',
};

/** The variant of a decoration; an unknown decoration (or none) has no variant. */
export function variantOf(decoration: Decoration | null | undefined): Variant | undefined {
  return decoration ? VARIANTS[decoration] : undefined;
}

/** The decoration of an item of a time component (a calendar event, a bar, a lane): a variant other than `primary`. */
export function statusOf(decoration: Decoration | null | undefined): Exclude<Variant, 'primary'> | undefined {
  const variant = variantOf(decoration);
  return variant === 'primary' ? undefined : variant;
}

/** A value of the contract that may be `null` as an optional prop of a Pyro component. */
export function opt<T>(value: T | null | undefined): T | undefined {
  return value ?? undefined;
}
