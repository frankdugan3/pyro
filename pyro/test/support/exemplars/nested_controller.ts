// The controller of Pyro.Exemplars.NestedController: a list's click
// becomes `pick` with the list, and the note's `undo` becomes `undo`.
import type { Context } from "./nested_controller.context";

export function picked(_root: HTMLElement, _detail: object, context: Context, list: number): void {
  context.emit("pick", { list });
}

export function undone(_root: HTMLElement, _detail: object, context: Context): void {
  context.emit("undo");
}
