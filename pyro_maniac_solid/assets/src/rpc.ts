// The reads and the actions, through the RPC functions that AshTypescript
// generates (`mix ash_typescript.codegen`). The runtime calls them by the
// names that the caller gives; the application gives the module of the generated
// functions (`import * as rpc from "./generated/ash_rpc"`).

import { withoutNulls } from './nil';
import type { Selection } from './types';

/** The client names of the arguments of a move action (`target_id`, `placement`). */
export interface MoveArguments {
  target: string;
  placement: string;
}

export type RpcModule = Record<string, any>;

export interface RpcError {
  type: string;
  message: string;
  shortMessage?: string;
  vars?: Record<string, unknown>;
  fields: string[];
  path: string[];
}

export type RpcResult<T> = { success: true; data: T; metadata?: unknown } | { success: false; errors: RpcError[] };

export interface ReadPage<T> {
  results: T[];
  count: number | null;
  hasMore: boolean;
  nextPage: string | null;
  previousPage: string | null;
}

export interface ReadArgs {
  fields: Selection;
  filter?: unknown;
  sort?: string[] | null;
  page?: Record<string, unknown> | null;
  input?: Record<string, unknown>;
}

/**
 * The records of a bulk action (`PyroManiac.Bulk.Rpc`): their ids, or every
 * record that a filter matches (the filter of the list, and a filter of the
 * renderer: the lane of a board, the range of a calendar).
 */
export type BulkSelection =
  | { ids: string[] }
  | { filter?: Record<string, unknown> | null; extra?: Record<string, unknown> | null };

export interface BulkConfirmData {
  /** The number of selected records. */
  total: number;
  /** The distinct messages, each with the number of records that gave it. */
  messages: { message: string; count: number }[];
}

export interface BulkResultData {
  total: number;
  ok: number;
  /** The errors of the records (`id` null: an error of the whole run). */
  errors: { id: string | null; message: string }[];
  /** The run rolled back as a whole: it changed nothing (`transaction :all`, `rollback_on_error? true`). */
  rolledBack: boolean;
}

/** The call of a bulk action: the read of the selection (an exposed read; the primary read by default), the selection, and the inputs of its form. */
export interface BulkArgs {
  readAction?: string | null;
  selection: BulkSelection;
  input?: Record<string, unknown>;
}

/** The selection of every record that a list matches, from the URL params of the list (`PyroManiac.ListState`). */
export function listSelection(params: Record<string, string>, extra: Record<string, unknown> | null): BulkSelection {
  const json = (text: string | undefined): Record<string, unknown> | null => {
    if (!text) return null;
    try {
      const value: unknown = JSON.parse(text);
      return isRecord(value) ? value : null;
    } catch {
      return null;
    }
  };
  return { filter: json(params.f), extra };
}

/** The arguments of a bulk call; `input` only when the form has values (an action without inputs has no `input`). */
export function bulkInput(args: BulkArgs): Record<string, unknown> {
  const call: Record<string, unknown> = { selection: args.selection };
  if (args.readAction) call.readAction = args.readAction;
  if (args.input && Object.keys(args.input).length) call.input = args.input;
  return call;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** The text of an error, with its variables filled. */
export function errorMessage(error: RpcError): string {
  // A required field: the message of the validation (the field shows it).
  if (error.type === 'required' && error.fields?.length) return 'is required';
  // Ash puts its bread crumbs (where the error came from) before the message.
  let message = (error.message || error.shortMessage || error.type).replace(/^Bread Crumbs:\n(?:[ \t]+>.*\n)*\s*/, '');
  for (const [key, value] of Object.entries(error.vars ?? {})) {
    message = message.replaceAll(`%{${key}}`, String(value));
  }
  return message;
}

/**
 * The input of a move action (`PyroManiac.Ordering`, `PyroManiac.KanBan`):
 * its arguments `target_id` and `placement` (their client names),
 * and other inputs (the new lane of a card).
 */
export function moveInput(
  names: MoveArguments,
  target: string | null,
  placement: 'before' | 'after' | 'last',
  other: Record<string, unknown> = {},
): Record<string, unknown> {
  return { ...other, [names.target]: target, [names.placement]: placement };
}

export class Rpc {
  constructor(
    private module: RpcModule,
    private headers: () => Record<string, string> = () => ({}),
  ) {}

  private fn(name: string | null | undefined): (args: any) => Promise<RpcResult<any>> {
    const fn = name ? this.module[name] : undefined;
    if (typeof fn !== 'function') {
      throw new Error(`PyroManiac.Solid: the RPC function ${name} is not in the generated module. Run mix ash_typescript.codegen.`);
    }
    return fn;
  }

  private csrf(): Record<string, string> {
    const build = this.module.buildCSRFHeaders;
    return { ...(typeof build === 'function' ? build() : {}), ...this.headers() };
  }

  /** A read: a page of records (with `page`), or all of them. */
  async read<T = any>(name: string | null, args: ReadArgs): Promise<RpcResult<ReadPage<T>>> {
    const call: Record<string, unknown> = { fields: args.fields, headers: this.csrf() };
    if (args.filter) call.filter = args.filter;
    if (args.sort && args.sort.length) call.sort = args.sort;
    if (args.page) call.page = args.page;
    if (args.input && Object.keys(args.input).length) call.input = args.input;

    const result = await this.fn(name)(call);
    if (!result.success) return result;
    const data: any = result.data;
    // The records' nils are `undefined` (`withoutNulls`); the page's own
    // fields (`count`, `nextPage`) keep `null`.
    if (Array.isArray(data)) {
      return { success: true, data: { results: withoutNulls(data), count: data.length, hasMore: false, nextPage: null, previousPage: null } };
    }
    return {
      success: true,
      data: {
        results: withoutNulls(data?.results ?? []),
        count: data?.count ?? null,
        hasMore: Boolean(data?.hasMore),
        nextPage: data?.nextPage ?? null,
        previousPage: data?.previousPage ?? null,
      },
    };
  }

  /** One record by its primary key, with the read action of a view. */
  async get<T = any>(name: string | null, key: string, id: string, fields: Selection): Promise<RpcResult<T | null>> {
    const result = await this.read<T>(name, { fields, filter: { [key]: { eq: id } }, page: { limit: 1 } });
    if (!result.success) return result;
    return { success: true, data: result.data.results[0] ?? null };
  }

  /** A create, an update (with `identity`), a destroy, or a generic action. */
  async run<T = any>(
    name: string | null,
    args: { input?: Record<string, unknown>; identity?: unknown; fields?: Selection; context?: Record<string, unknown> },
  ): Promise<RpcResult<T>> {
    const call: Record<string, unknown> = { headers: this.csrf() };
    if (args.input) call.input = args.input;
    if (args.identity !== undefined) call.identity = args.identity;
    if (args.fields) call.fields = args.fields;
    if (args.context) call.context = args.context;
    const result = await this.fn(name)(call);
    // The record (or the value) that the action gives: its nils are `undefined`.
    return result?.success ? { ...result, data: withoutNulls(result.data) } : result;
  }

  /** The server validation of an action (`validate*`), when it is generated. */
  async validate(name: string | null, args: { input: Record<string, unknown>; identity?: unknown }): Promise<RpcResult<unknown> | null> {
    if (!name || typeof this.module[name] !== 'function') return null;
    const call: Record<string, unknown> = { input: args.input, headers: this.csrf() };
    if (args.identity !== undefined) call.identity = args.identity;
    return this.module[name](call);
  }

  /** Runs a bulk action on a selection in one call (`bulk<Action><Plural>`, `PyroManiac.Bulk.Rpc`). */
  async bulk(name: string | null, args: BulkArgs): Promise<RpcResult<BulkResultData>> {
    return this.fn(name)({ input: bulkInput(args), fields: ['total', 'ok', 'rolledBack', { errors: ['id', 'message'] }], headers: this.csrf() });
  }

  /** The confirmation of a bulk action: its `confirm` expression evaluated on every selected record. */
  async bulkConfirm(name: string | null, args: BulkArgs): Promise<RpcResult<BulkConfirmData>> {
    return this.fn(name)({ input: bulkInput(args), fields: ['total', { messages: ['message', 'count'] }], headers: this.csrf() });
  }

  has(name: string | null | undefined): boolean {
    return Boolean(name && typeof this.module[name] === 'function');
  }
}
