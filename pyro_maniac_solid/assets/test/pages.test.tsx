// The pages of the app and the routes of the server:
//
// * with the app's `routes`, `go` loads a path of no page in full (a LiveView
//   of the same server), and the router's `*404` (`ServerFallback`) does the
//   same for a link that the router took;
// * a `module` item of the navigation is a route of the server;
// * `PageAccess` checks the page of a route as the navigation checks its
//   item (the companion's `page`), and shows "Not allowed" when refused.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createSignal, flush } from 'solid-js';
import { cleanup, render } from './support/render';
import { PyroManiacProvider, serverHref, usePyro, type RouterAdapter } from '../src/context';
import { pyroManiacServerRoute } from '../src/action';
import { landedHere, PageAccess, resetPageAccess, ServerFallback } from '../src/pages';
import { serverRoutesOf } from '../src/navigation';
import type { LayerRoute } from '../src/layers';

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

const page = () => null;
const routes: LayerRoute[] = [
  { path: '/batches', component: page },
  { path: '/batches/:id', component: page },
  { path: '/widgets', component: page },
];

function fakeRouter(pathname: string) {
  const [location, setLocation] = createSignal({ pathname, search: '' });
  const navigate = vi.fn((href: string) => setLocation({ pathname: href.split('?')[0], search: '' }));
  const router: RouterAdapter = { location, navigate };
  return { router, navigate, setLocation };
}

// The answers of the companion's `page`, by route.
function stubCompanion(allowed: Record<string, boolean>) {
  const fetch = vi.fn(async (_url: string, init: { body: string }) => {
    const { route } = JSON.parse(init.body) as { route: string };
    return new Response(JSON.stringify({ allowed: allowed[route] ?? true }), { status: 200 });
  });
  vi.stubGlobal('fetch', fetch);
  return fetch;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  resetPageAccess();
});

describe('the routes of the server', () => {
  it('with the app pages, a path of no page is the server’s', () => {
    expect(serverHref('/batches/b1?tab=x', routes)).toBe(false);
    expect(serverHref('/hsm-settings', routes)).toBe(true);
    expect(serverHref('/hsm-settings')).toBe(false);
    pyroManiacServerRoute('/live/:id');
    expect(serverHref('/live/7')).toBe(true);
  });

  it('go: the router for a page, a full navigation for the server', async () => {
    const assign = vi.fn();
    vi.stubGlobal('location', { ...window.location, assign, replace: vi.fn(), href: window.location.href });
    const { router, navigate } = fakeRouter('/batches');
    let go!: (href: string) => Promise<void>;
    render(() => (
      <PyroManiacProvider rpc={{} as never} router={router} routes={routes}>
        {(() => {
          go = usePyro().go;
          return null;
        })()}
      </PyroManiacProvider>
    ));

    await go('/batches/b1');
    await go('/hsm-settings');

    expect(navigate).toHaveBeenCalledWith('/batches/b1', undefined);
    expect(navigate).not.toHaveBeenCalledWith('/hsm-settings', undefined);
    expect(assign).toHaveBeenCalledWith('/hsm-settings');
  });

  it('the 404 of the router: the URL that loaded the app is a page that does not exist', () => {
    expect(landedHere()).toBe(true);
    const { getByText } = render(() => <ServerFallback fallback={<p>Not found</p>} />);
    expect(getByText('Not found')).toBeTruthy();
  });

  it('the 404 of the router: a path that the router reached loads in full', () => {
    const replace = vi.fn();
    vi.stubGlobal('location', { ...window.location, href: 'http://localhost/hsm-settings', replace });
    const { container } = render(() => <ServerFallback fallback={<p>Not found</p>} />);
    expect(replace).toHaveBeenCalledWith('http://localhost/hsm-settings');
    expect(container.textContent).toBe('');
  });

  it('the module items and commands of a navigation', () => {
    const data = {
      tree: [
        { kind: 'item' as const, name: 'widgets', label: 'W', href: '/widgets', server: false },
        { kind: 'group' as const, name: 'g', label: 'G', items: [{ kind: 'item' as const, name: 'live', label: 'L', href: '/live/dashboard', server: true }] },
      ],
      palette: { hotkey: 'k', placeholder: '', navigation: true, commands: [{ name: 'c', label: 'C', href: '/live/dashboard?x', server: true }] },
    };
    expect(serverRoutesOf(data)).toEqual(['/live/dashboard']);
  });
});

describe('PageAccess', () => {
  function mount(pathname: string) {
    const { router, setLocation } = fakeRouter(pathname);
    const view = render(() => (
      <PyroManiacProvider rpc={{} as never} router={router} routes={routes}>
        <PageAccess>
          <p>The page</p>
        </PageAccess>
      </PyroManiacProvider>
    ));
    return { ...view, setLocation };
  }

  it('shows the page that the actor may open', async () => {
    const fetch = stubCompanion({ '/batches/:id': true });
    const { container } = mount('/batches/b1');
    await settle();
    expect(container.textContent).toContain('The page');
    expect(JSON.parse(fetch.mock.calls[0][1].body)).toEqual({ route: '/batches/:id' });
  });

  it('a refused page shows Not allowed, not the page', async () => {
    stubCompanion({ '/widgets': false });
    const { container, setLocation } = mount('/widgets');
    await settle();
    expect(container.textContent).not.toContain('The page');
    expect(container.textContent).toContain('Not allowed');

    // Another page asks again; its own answer decides.
    setLocation({ pathname: '/batches', search: '' });
    await settle();
    expect(container.textContent).toContain('The page');
  });

  it('a failed check opens the page: the policies protect its data', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => new Response('{}', { status: 500 })));
    const { container } = mount('/widgets');
    await settle();
    expect(container.textContent).toContain('The page');
  });
});
