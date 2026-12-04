import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render, screen } from '@solidjs/testing-library';
import { flush } from 'solid-js';
import { Preferences } from '@pyro/solid';
import { PyroManiacProvider, usePyro, type RouterAdapter } from 'pyro-maniac-solid';

afterEach(() => {
  cleanup();
  localStorage.clear();
  document.documentElement.removeAttribute('data-pyro-theme');
});

const router: RouterAdapter = { location: () => ({ pathname: '/', search: '' }), navigate: () => {} };

// The shell of the provider's components, as App.tsx renders it.
function Shell() {
  const ui = usePyro().components;
  return (
    <ui.AppShell brand={<span>Brewery</span>} nav={<nav aria-label="Main" />} headerEnd={<Preferences />}>
      <p>Content</p>
    </ui.AppShell>
  );
}

const shell = () =>
  render(() => (
    <PyroManiacProvider rpc={{}} router={router}>
      <Shell />
    </PyroManiacProvider>
  ));

describe('AppShell', () => {
  it('renders the frame, the skip link, and the menu button', () => {
    shell();
    const main = screen.getByRole('main');
    const skip = screen.getByRole('link', { name: 'Skip to content' });
    expect(skip.getAttribute('href')).toBe(`#${main.id}`);
    const open = screen.getByRole('button', { name: 'Open the menu' });
    expect(open.getAttribute('aria-expanded')).toBe('false');
    expect(open.closest('.pyro-app-shell')).toBeTruthy();
  });

  it('applies and stores the theme that Preferences picks', () => {
    shell();
    fireEvent.click(screen.getByRole('button', { name: 'Preferences' }));
    // The menu is a popover, which jsdom does not show: the select is found by its label.
    const theme = screen.getByLabelText('Theme') as HTMLSelectElement;
    theme.value = 'dark';
    fireEvent.change(theme);
    flush();
    expect(document.documentElement.getAttribute('data-pyro-theme')).toBe('dark');
    // Preferences saves each choice under its attribute's name.
    expect(localStorage.getItem('data-pyro-theme')).toBe('dark');
  });
});
