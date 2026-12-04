import { describe, expect, it } from 'vitest';
import {
  activityEvents,
  versionChanges,
  commentEvents,
  commentItems,
  notificationHref,
  notificationUrl,
} from '../src/collab';
import { applyPreferences } from '../src/preferences';
import { englishMessages } from '../src/messages';

describe('comments', () => {
  it('maps the thread: replies name their author, deleted comments lose their body, mine is the actor', () => {
    const items = commentItems(
      [
        {
          id: 'c1',
          body: 'Dry hop?',
          insertedAt: '2026-11-12T08:00:00Z',
          authorId: 'u1',
          authorName: 'Ana',
        },
        {
          id: 'c2',
          body: '@Ana yes',
          insertedAt: '2026-11-12T09:00:00Z',
          editedAt: '2026-11-12T09:05:00Z',
          authorId: 'u2',
          authorName: 'Ben',
          parentId: 'c1',
        },
        {
          id: 'c3',
          insertedAt: '2026-11-12T10:00:00Z',
          deletedAt: '2026-11-12T10:01:00Z',
          authorId: 'u1',
          authorName: 'Ana',
        },
      ],
      'u2',
    );

    expect(items[0]).toEqual({
      id: 'c1',
      authorName: 'Ana',
      authorId: 'u1',
      body: 'Dry hop?',
      insertedAt: '2026-11-12T08:00:00Z',
    });
    expect(items[1]).toMatchObject({
      edited: true,
      mine: true,
      replyTo: 'Ana',
      body: '@Ana yes',
    });
    expect(items[2]).toMatchObject({ deleted: true });
    expect(items[2].body).toBeUndefined();
  });

  it('keeps the HTML of a body and the mentioned people', () => {
    const [item] = commentItems(
      [
        {
          id: 'c1',
          body: '**Hi** @Ben',
          bodyHtml: '<p><strong>Hi</strong> <a href="/people/u2">@Ben</a></p>',
          mentionedPeople: [{ id: 'u2', name: 'Ben' }],
          insertedAt: '2026-11-12T08:00:00Z',
          authorName: 'Ana',
        },
      ],
      null,
    );
    expect(item).toMatchObject({
      bodyHtml: '<p><strong>Hi</strong> <a href="/people/u2">@Ben</a></p>',
      mentioned: [{ id: 'u2', name: 'Ben' }],
    });
  });
});

describe('comment events', () => {
  const m = englishMessages.m;

  it('a comment is an event, oldest first; a deleted one says so', () => {
    expect(
      commentEvents(
        [
          {
            id: 'c2',
            insertedAt: '2026-11-12T09:00:00Z',
            deletedAt: '2026-11-12T10:00:00Z',
            authorName: 'Ben',
          },
          {
            id: 'c1',
            body: 'Dry hop\n tomorrow',
            insertedAt: '2026-11-12T08:00:00Z',
            authorName: 'Ana',
          },
        ],
        m,
      ),
    ).toEqual([
      {
        id: 'c1',
        date: '2026-11-12T08:00:00Z',
        label: 'Ana commented: Dry hop tomorrow',
        decoration: 'info',
      },
      {
        id: 'c2',
        date: '2026-11-12T09:00:00Z',
        label: 'Ben deleted a comment',
        decoration: 'info',
      },
    ]);
  });
});

describe('activity', () => {
  const fields = {
    stage: {
      label: 'Stage',
      kind: 'enum',
      labels: ['brewing', 'In the kettle'],
    },
    notes: { label: 'Notes', kind: 'string', labels: [] },
    brewer_id: { label: 'Brewer', kind: 'ref', labels: [] },
  };
  const options = {
    fields,
    actions: { update: 'Update', advance: 'Advance' },
    actor: { field: 'user', label: 'name' },
    mode: 'changes_only',
  };
  const show = (value: unknown, field: { kind: string; labels: string[] }) => {
    const i = field.labels.indexOf(String(value));
    return i >= 0 ? field.labels[i + 1] : String(value);
  };

  it('labels versions by action, fields and enum values, merged with the comments by time', () => {
    const events = activityEvents(
      [
        {
          id: 'v1',
          versionActionType: 'create',
          versionActionName: 'create',
          versionInsertedAt: '2026-11-12T08:00:00Z',
          changes: { stage: 'planned' },
          user: { name: 'Ana' },
        },
        {
          id: 'v2',
          versionActionType: 'update',
          versionActionName: 'advance',
          versionInsertedAt: '2026-11-12T10:00:00Z',
          changes: { stage: 'brewing' },
          user: { name: 'Ana' },
        },
        {
          id: 'v3',
          versionActionType: 'update',
          versionActionName: 'update',
          versionInsertedAt: '2026-11-12T11:00:00Z',
          changes: { notes: 'Smells\n of citrus.', brewer_id: 'u2', secret: 'x' },
        },
        {
          id: 'v4',
          versionActionType: 'update',
          versionActionName: 'update',
          versionInsertedAt: '2026-11-12T12:00:00Z',
          changes: { notes: null },
          user: { name: 'Ben' },
        },
      ],
      [
        {
          id: 'c1',
          body: 'Looks good.',
          insertedAt: '2026-11-12T09:00:00Z',
          authorName: 'Ben',
        },
      ],
      options,
      englishMessages,
      show,
    );

    expect(events.map((e) => e.label)).toEqual([
      'Ana created it',
      'Ben commented: Looks good.',
      'Ana ran Advance: Stage to In the kettle',
      'Someone changed Notes to Smells of citrus., Brewer',
      'Ben changed Notes to empty',
    ]);
    expect(events[0]).toMatchObject({ id: 'version-v1', decoration: 'success' });
  });

  it('reads the changes of each tracking mode', () => {
    const versions = [
      { id: 'a', versionInsertedAt: '1', changes: { stage: 'planned', notes: 'x' } },
      { id: 'b', versionInsertedAt: '2', changes: { stage: 'brewing', notes: 'x' } },
    ];
    expect(versionChanges(versions, 'snapshot')).toEqual([[], [{ field: 'stage', value: 'brewing' }]]);
    expect(versionChanges([{ id: 'a', versionInsertedAt: '1', changes: { stage: { from: 'planned', to: 'brewing' }, notes: { unchanged: 'x' } } }], 'full_diff')).toEqual([
      [{ field: 'stage', value: 'brewing' }],
    ]);
    expect(versionChanges([{ id: 'a', versionInsertedAt: '1', changes: { brewDate: '2026-01-01' } }], 'previous_values')).toEqual([[{ field: 'brew_date' }]]);
  });
});

describe('notifications', () => {
  it('opens the page of the first subject it has', () => {
    const subjects = [{ field: 'batchId', route: '/batches/:id' }];
    expect(notificationHref({ id: 'n1', batchId: 'b 1' }, subjects)).toBe(
      '/batches/b%201',
    );
    expect(notificationHref({ id: 'n1' }, subjects)).toBeNull();
  });

  it('downloads the file of an export that is ready', () => {
    expect(
      notificationUrl({
        id: 'n1',
        values: { label: 'batches.csv', url: '/exports/e1' },
      }),
    ).toBe('/exports/e1');
    expect(
      notificationUrl({
        id: 'n1',
        values: { url: 'https://elsewhere.test/x' },
      }),
    ).toBeNull();
    expect(notificationUrl({ id: 'n1', values: { label: 'B-1' } })).toBeNull();
  });
});

describe('preferences', () => {
  it('applies saved values to the page and the storage', () => {
    const events: unknown[] = [];
    const listener = (event: Event) =>
      events.push((event as CustomEvent).detail);
    window.addEventListener('pyro-locale', listener);
    applyPreferences({ 'data-theme': 'dark', 'pyro-locale': 'de' });
    window.removeEventListener('pyro-locale', listener);

    expect(document.documentElement.getAttribute('data-theme')).toBe('dark');
    expect(localStorage.getItem('pyro-locale')).toBe('de');
    expect(document.cookie).toContain('pyro_locale=de');
    expect(events).toEqual([{ key: 'pyro-locale', value: 'de' }]);
  });
});
