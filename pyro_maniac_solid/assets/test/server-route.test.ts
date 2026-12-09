// A `:pm-to` to a route of the server (`:pm-to="/sign-out"`): a click on its link
// goes past the app's router, after the guard of unsaved changes.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { pyroManiacGoServer, pyroManiacServerRoute, setServerGuard } from '../src/action';

const link = (href: string) => {
  const a = document.createElement('a');
  a.href = href;
  document.body.append(a);
  return a;
};

// What the router would see: the click, unless the link is the server's.
const routerSees = () => {
  const seen: string[] = [];
  const listener = (event: MouseEvent) => {
    if (!event.defaultPrevented) seen.push((event.target as HTMLAnchorElement).getAttribute('href') ?? '');
    event.preventDefault();
  };
  document.addEventListener('click', listener);
  return { seen, stop: () => document.removeEventListener('click', listener) };
};

afterEach(() => {
  document.body.innerHTML = '';
  setServerGuard(null);
});

describe('a route of the server', () => {
  it('takes the click of its links from the router, and asks the guard first', async () => {
    const guard = vi.fn(() => Promise.resolve(false));
    setServerGuard(guard);
    pyroManiacServerRoute('/sign-out');
    const router = routerSees();

    link('/sign-out').click();
    link('/batches').click();
    await Promise.resolve();

    expect(router.seen).toEqual(['/batches']);
    expect(guard).toHaveBeenCalledTimes(1);
    router.stop();
  });

  it('on an event: the handler asks the guard', async () => {
    const guard = vi.fn(() => Promise.resolve(false));
    setServerGuard(guard);

    pyroManiacGoServer('/sign-out')();
    await Promise.resolve();

    expect(guard).toHaveBeenCalledTimes(1);
  });
});
