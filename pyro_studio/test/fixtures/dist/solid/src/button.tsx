export function Button(props: { children?: unknown }) {
  return <button class="pyro-button">{props.children as never}</button>;
}
