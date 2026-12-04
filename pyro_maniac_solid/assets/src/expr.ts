// The evaluator of the `visible?` expressions in the client (the AST of
// PyroManiac.Solid.Json.expr/1). It evaluates the attributes and arguments
// of the form, `parent(...)`, literals, the boolean operators, the
// comparisons, `is_nil`, `in`, `if`, and a few string functions. Anything
// else is not known: `evaluate` gives `undefined`.

/** An expression (the AST of `PyroManiac.Solid.Json.expr/1`). */
export type Expr =
  | { op: string; args: Expr[] }
  | { ref: string; path: string[] }
  | { parent: Expr }
  | { arg: string }
  | { actor: string[] }
  | { lit: unknown }
  | { list: Expr[] }
  | { unsupported: string };

export interface Scope {
  /** The values of the form at the level of the node (snake case names). */
  values: Record<string, unknown>;
  /** The values of the form one level up. */
  parent?: Record<string, unknown>;
  /** The arguments (`^arg(:name)`): the inputs of the form. */
  args?: Record<string, unknown>;
}

class Unknown extends Error {}

/** The value of an expression, or `undefined` when it is not known in the client. */
export function evaluate(expr: Expr, scope: Scope): unknown {
  try {
    return run(expr, scope);
  } catch (error) {
    if (error instanceof Unknown) return undefined;
    throw error;
  }
}

/** Whether an expression can run in the client. */
export function supported(expr: Expr | null): boolean {
  if (!expr) return true;
  if ('unsupported' in expr || 'actor' in expr) return false;
  if ('op' in expr) return knownOps.has(expr.op) && expr.args.every(supported);
  if ('parent' in expr) return supported(expr.parent);
  if ('list' in expr) return expr.list.every(supported);
  if ('ref' in expr) return expr.path.length === 0;
  return true;
}

/** `visible?`: true unless the expression gives false or nil. `undefined` when not known. */
export function visible(expr: Expr | null, scope: Scope): boolean | undefined {
  if (!expr) return true;
  if (!supported(expr)) return undefined;
  const value = evaluate(expr, scope);
  if (value === undefined) return undefined;
  return !(value === false || value === null);
}

const knownOps = new Set([
  'and',
  'or',
  'not',
  '==',
  '!=',
  '<',
  '>',
  '<=',
  '>=',
  'in',
  'is_nil',
  'if',
  'contains',
  'string_length',
  'string_downcase',
  '+',
  '-',
  '*',
  '/',
]);

function run(expr: Expr, scope: Scope): unknown {
  if ('lit' in expr) return normalize(expr.lit);
  if ('list' in expr) return expr.list.map((e) => run(e, scope));
  if ('ref' in expr) {
    if (expr.path.length > 0) throw new Unknown();
    return normalize(scope.values[expr.ref]);
  }
  if ('arg' in expr) return normalize((scope.args ?? scope.values)[expr.arg]);
  if ('parent' in expr) {
    if (!scope.parent) throw new Unknown();
    return run(expr.parent, { values: scope.parent, args: scope.args });
  }
  if ('unsupported' in expr || 'actor' in expr) throw new Unknown();

  const args = expr.args;
  const value = (i: number) => run(args[i], scope);

  switch (expr.op) {
    case 'and': {
      const left = value(0);
      return truthy(left) ? value(1) : left;
    }
    case 'or': {
      const left = value(0);
      return truthy(left) ? left : value(1);
    }
    case 'not':
      return !truthy(value(0));
    case '==':
      return equal(value(0), value(1));
    case '!=':
      return !equal(value(0), value(1));
    case '<':
    case '>':
    case '<=':
    case '>=':
      return compare(expr.op, value(0), value(1));
    case 'in': {
      const list = value(1);
      return Array.isArray(list) && list.some((item) => equal(value(0), item));
    }
    case 'is_nil':
      return value(0) === null || value(0) === undefined;
    case 'if':
      return truthy(value(0)) ? value(1) : args[2] ? value(2) : null;
    case 'contains': {
      const left = value(0);
      const right = value(1);
      if (left == null || right == null) return null;
      return String(left).includes(String(right));
    }
    case 'string_length': {
      const v = value(0);
      return v == null ? null : String(v).length;
    }
    case 'string_downcase': {
      const v = value(0);
      return v == null ? null : String(v).toLowerCase();
    }
    case '+':
    case '-':
    case '*':
    case '/': {
      const a = number(value(0));
      const b = number(value(1));
      if (a === null || b === null) return null;
      return expr.op === '+' ? a + b : expr.op === '-' ? a - b : expr.op === '*' ? a * b : b === 0 ? null : a / b;
    }
    default:
      throw new Unknown();
  }
}

const truthy = (value: unknown) => !(value === false || value === null || value === undefined);

// An enum value is a string in the client and an atom in the expression:
// both are strings here. A number in a string (a decimal) compares as a number.
function normalize(value: unknown): unknown {
  if (value === undefined) return null;
  return value;
}

function number(value: unknown): number | null {
  if (typeof value === 'number') return value;
  if (typeof value === 'string' && value.trim() !== '' && !Number.isNaN(Number(value))) return Number(value);
  return null;
}

function equal(a: unknown, b: unknown): boolean {
  if (a === null || b === null) return a === b;
  const na = number(a);
  const nb = number(b);
  if (na !== null && nb !== null && (typeof a === 'number' || typeof b === 'number')) return na === nb;
  return String(a) === String(b);
}

function compare(op: string, a: unknown, b: unknown): boolean | null {
  if (a === null || b === null) return null;
  const na = number(a);
  const nb = number(b);
  const [x, y] = na !== null && nb !== null ? [na, nb] : [String(a), String(b)];
  switch (op) {
    case '<':
      return x < y;
    case '>':
      return x > y;
    case '<=':
      return x <= y;
    default:
      return x >= y;
  }
}
