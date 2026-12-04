// The controller of Pyro.Components.FileInput, a drop zone with a "Choose
// files" button over a hidden file input. The button opens the browser's
// file dialog; the files chosen there, or dropped on the zone, go out as
// `change` with the `File` objects. A dropped file that the input does not
// accept is left out, and the zone says so (its `refused` part shows).
// With a LiveView upload the input is `<.live_file_input>` and the zone a
// `phx-drop-target`: LiveView takes the files, and this only marks the
// zone while a file is over it. Attributes go through `js`, so a LiveView
// patch keeps them.
import type { Context } from "./file_input.context";

const inputOf = (el: Element): HTMLInputElement | null =>
  el.closest('[data-part~="zone"]')?.querySelector<HTMLInputElement>('input[type="file"]') ?? null;

/** Whether the input's `accept` takes the file: a type, a group (`image/*`) or an extension. */
function accepts(accept: string, file: File): boolean {
  const kinds = accept
    .split(",")
    .map((kind) => kind.trim().toLowerCase())
    .filter((kind) => kind !== "");
  if (kinds.length === 0) return true;
  const type = file.type.toLowerCase();
  const name = file.name.toLowerCase();
  return kinds.some((kind) =>
    kind.startsWith(".") ? name.endsWith(kind) : kind.endsWith("/*") ? type.startsWith(kind.slice(0, -1)) : type === kind,
  );
}

const liveUpload = (input: HTMLInputElement): boolean => input.hasAttribute("data-phx-upload-ref");

export function browse(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  inputOf(button)?.click();
}

export function chosen(input: HTMLInputElement, _event: Event, { emit }: Context): void {
  if (liveUpload(input)) return;
  emit("change", { files: Array.from(input.files ?? []) });
}

export function over(zone: HTMLElement, event: DragEvent, { js }: Context): void {
  const input = inputOf(zone);
  if (!input || input.disabled) return;
  event.preventDefault();
  if (!zone.hasAttribute("data-over")) js.setAttribute(zone, "data-over", "");
}

export function out(zone: HTMLElement, event: DragEvent, { js }: Context): void {
  if (event.relatedTarget instanceof Node && zone.contains(event.relatedTarget)) return;
  js.removeAttribute(zone, "data-over");
}

export function drop(zone: HTMLElement, event: DragEvent, { emit, js }: Context): void {
  js.removeAttribute(zone, "data-over");
  const input = inputOf(zone);
  if (!input || input.disabled || liveUpload(input)) return;
  event.preventDefault();
  const files = Array.from(event.dataTransfer?.files ?? []);
  const taken = files.filter((file) => accepts(input.accept, file));
  const refused = zone.querySelector('[data-part~="refused"]');
  if (refused && taken.length < files.length) js.removeAttribute(refused, "hidden");
  else if (refused) js.setAttribute(refused, "hidden", "");
  const kept = input.multiple ? taken : taken.slice(0, 1);
  if (kept.length > 0) emit("change", { files: kept });
}
