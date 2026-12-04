// The controller of Pyro.Exemplars.Controller: ArrowRight and ArrowLeft move
// the focus among the buttons of the root.
export function keydown(root: HTMLElement, event: KeyboardEvent): void {
  const step = event.key === "ArrowRight" ? 1 : event.key === "ArrowLeft" ? -1 : 0;
  if (step === 0) return;
  const items = Array.from(root.querySelectorAll<HTMLElement>("button"));
  const i = items.findIndex((el) => el === document.activeElement);
  items[(i + step + items.length) % items.length]?.focus();
  event.preventDefault();
}
