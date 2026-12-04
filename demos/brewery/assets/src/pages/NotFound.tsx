import { usePyro } from 'pyro-maniac-solid';

// A path that no route has: a page with its title (the h1), and a way back.
export default function NotFound() {
  const ui = usePyro().components;
  return (
    <>
      <ui.PageHeader title="Page not found" level={1} />
      <ui.EmptyState
        icon="search"
        title="This page does not exist"
        description="The link may be old. The menu has every page of the brewery."
        action={<ui.Button label="Go to the dashboard" variant="primary" href="/" />}
      />
    </>
  );
}
