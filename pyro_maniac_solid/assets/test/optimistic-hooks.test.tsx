// The optimistic interactions of the hooks: an inline cell edit, a
// comment's post, edit and delete, a notification read.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createSignal, flush } from 'solid-js';
import { cleanup, fireEvent, render } from './support/render';
import { PyroManiacProvider, type RouterAdapter } from '../src/context';
import { createEdits, type Edits } from '../src/edit';
import { createComments, createNotifications } from '../src/collab';
import { createRead, type Read } from '../src/read';
import type { RpcResult } from '../src/rpc';
import { toast } from '../src/pyro';

vi.mock('../src/pyro', async (original) => ({ ...(await original<typeof import('../src/pyro')>()), toast: vi.fn() }));

afterEach(() => {
  cleanup();
  vi.mocked(toast).mockClear();
});

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((r) => (resolve = r));
  return { promise, resolve };
}

const page = <T,>(results: T[]): RpcResult<unknown> => ({
  success: true,
  data: { results, count: results.length, hasMore: false, nextPage: null, previousPage: null },
});

const router = (): RouterAdapter => {
  const [location] = createSignal({ pathname: '/', search: '' });
  return { location, navigate: vi.fn() };
};

function mount(rpc: Record<string, (args: any) => Promise<RpcResult<unknown>>>, setup: () => (() => unknown) | void) {
  function Page() {
    const view = setup();
    return <>{view ? view() : null}</>;
  }
  render(() => (
    <PyroManiacProvider rpc={rpc as never} router={router()} actor={() => ({ id: 'u1', name: 'Ana Lima' })}>
      <Page />
    </PyroManiacProvider>
  ));
}

describe('an inline cell edit', () => {
  it('closes and shows the value at once, sends the version, and goes back with the error when it fails', async () => {
    const answer = deferred<RpcResult<unknown>>();
    const update = vi.fn(() => answer.promise);
    let read!: Read<{ id: string; stage: string; version: number }>;
    let edits!: Edits;
    mount({ listBatches: async () => page([{ id: 'b1', stage: 'planned', version: 3 }]), updateBatch: update }, () => {
      read = createRead({ action: 'listBatches', resource: 'App.Batch', fields: ['id', 'stage', 'version'] });
      edits = createEdits({
        columns: {
          stage: {
            resource: 'App.Batch',
            action: 'update',
            rpc: 'updateBatch',
            client: 'stage',
            spec: { name: 'stage', kind: 'string', label: 'Stage' },
            version: 'version',
            read: 'listBatches',
          },
        },
        managed: true,
      });
      // The editor of the cell, as the table's `editor` slot renders it.
      return () => (read.rows.length ? edits.editor({ row: read.rows[0], column: 'stage' }) : null);
    });
    await settle();

    edits.start()({ id: 'b1', column: 'stage' });
    await settle();
    const input = document.querySelector<HTMLInputElement>('[data-part="cell-editor"] input')!;
    fireEvent.input(input, { target: { value: 'brewing' } });
    flush();
    edits.commit()({ id: 'b1', column: 'stage' });
    await settle();

    expect(read.rows[0].stage).toBe('brewing');
    expect(edits.rows(read.rows)[0].editing).toBeUndefined();
    expect(update).toHaveBeenCalledWith(
      expect.objectContaining({ identity: 'b1', input: { stage: 'brewing', expectedVersion: 3 }, fields: ['id', 'stage', 'version'] }),
    );

    answer.resolve({ success: false, errors: [{ type: 'invalid', message: 'is not allowed', fields: ['stage'], path: [] }] });
    await settle();
    expect(read.rows[0].stage).toBe('planned');
    expect(toast).toHaveBeenCalledWith({ decoration: 'danger', title: 'Not saved', message: 'is not allowed' });
  });
});

describe('an inline edit of a list', () => {
  // A list of enum values: a multi-select Combobox with the values' labels; it saves the list.
  it('edits a list of enum values with a multi-select and sends the list', async () => {
    const update = vi.fn(async () => ({ success: true, data: { id: 'b1', hops: ['citra', 'mosaic'], version: 4 } }) as RpcResult<unknown>);
    let read!: Read<{ id: string; hops: string[]; version: number }>;
    let edits!: Edits;
    mount({ listBatches: async () => page([{ id: 'b1', hops: ['citra', 'mosaic'], version: 3 }]), updateBatch: update }, () => {
      read = createRead({ action: 'listBatches', resource: 'App.Batch', fields: ['id', 'hops', 'version'] });
      edits = createEdits({
        columns: {
          hops: {
            resource: 'App.Batch',
            action: 'update',
            rpc: 'updateBatch',
            client: 'hops',
            spec: {
              name: 'hops',
              kind: 'list',
              label: 'Hops',
              options: [
                { value: 'citra', label: 'Citra' },
                { value: 'mosaic', label: 'Mosaic' },
              ],
            },
            version: 'version',
            read: 'listBatches',
          },
        },
        managed: true,
      });
      return () => (read.rows.length ? edits.editor({ row: read.rows[0], column: 'hops' }) : null);
    });
    await settle();

    edits.start()({ id: 'b1', column: 'hops' });
    await settle();
    const editor = document.querySelector('[data-part="cell-editor"]')!;
    expect(editor.querySelector('[role="combobox"]')).not.toBeNull();
    expect(editor.textContent).toContain('Citra');
    expect(editor.textContent).toContain('Mosaic');

    // A chip's Remove button takes the value out.
    const remove = [...editor.querySelectorAll('button')].find((b) => (b.getAttribute('aria-label') ?? '').includes('Mosaic'))!;
    fireEvent.click(remove);
    flush();
    edits.commit()({ id: 'b1', column: 'hops' });
    await settle();
    expect(update).toHaveBeenCalledWith(expect.objectContaining({ identity: 'b1', input: { hops: ['citra'], expectedVersion: 3 } }));
  });
});

describe('comments', () => {
  it('a post shows at once at the end of the thread, until the thread has it', async () => {
    let thread = [{ id: 'c1', body: 'First', insertedAt: '2026-12-01T10:00:00Z', authorId: 'u2', authorName: 'Ben' }];
    const posted = deferred<RpcResult<unknown>>();
    let comments!: ReturnType<typeof createComments>;
    mount(
      {
        commentThread: async () => page(thread),
        postComment: () => posted.promise,
        editComment: async () => ({ success: true, data: { id: 'c1' } }),
        deleteComment: async () => ({ success: false, errors: [{ type: 'forbidden', message: 'not yours', fields: [], path: [] }] }),
        commentPeople: async () => ({ success: true, data: [] }),
      },
      () => {
        comments = createComments({
          resource: 'App.Comment',
          parent: 'batchId',
          rpc: { thread: 'commentThread', create: 'postComment', edit: 'editComment', delete: 'deleteComment', people: 'commentPeople' },
          channel: 'Page',
          record: () => 'b1',
        });
      },
    );
    await settle();

    comments.onPost()({ body: 'Cheers', mentions: [], replyTo: '' });
    await settle();
    expect(comments.items().map((c) => [c.body, c.authorName, c.mine])).toEqual([
      ['First', 'Ben', undefined],
      ['Cheers', 'Ana Lima', true],
    ]);

    thread = [...thread, { id: 'c2', body: 'Cheers', insertedAt: '2026-12-01T10:01:00Z', authorId: 'u1', authorName: 'Ana Lima' }];
    posted.resolve({ success: true, data: { id: 'c2' } });
    await settle();
    await settle();
    expect(comments.items().map((c) => c.id)).toEqual(['c1', 'c2']);

    // A delete shows at once, and comes back with the error.
    comments.onDelete()({ id: 'c1' });
    await settle();
    await settle();
    expect(comments.items()[0].deleted).toBeUndefined();
    expect(toast).toHaveBeenCalledWith({ decoration: 'danger', title: 'The comment was not saved.', message: 'not yours' });
  });
});

describe('notifications', () => {
  it('a notification read goes at once, and comes back when the action fails', async () => {
    const marked = deferred<RpcResult<unknown>>();
    let notifications!: ReturnType<typeof createNotifications>;
    mount(
      {
        unreadNotifications: async () => page([{ id: 'n1', text: 'Assigned', insertedAt: '2026-12-01T10:00:00Z' }]),
        markRead: () => marked.promise,
        markAllRead: async () => ({ success: true, data: null }),
      },
      () => {
        notifications = createNotifications({
          resource: 'App.Notification',
          rpc: { unread: 'unreadNotifications', mark_read: 'markRead', mark_all_read: 'markAllRead' },
          subjects: [],
          channel: 'Page',
        });
      },
    );
    await settle();
    expect(notifications.items().map((n) => n.id)).toEqual(['n1']);

    void notifications.onRead()({ id: 'n1' });
    await settle();
    expect(notifications.items()).toEqual([]);

    marked.resolve({ success: false, errors: [{ type: 'forbidden', message: 'no', fields: [], path: [] }] });
    await settle();
    expect(notifications.items().map((n) => n.id)).toEqual(['n1']);
  });
});
