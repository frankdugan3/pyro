// A controller that calls the generated motion itself, which the
// generated code does (`Pyro.Template.ErrorsTest`).
import { motionMount } from "./motion_glue.motion";

export function mount(root: HTMLElement): void {
  motionMount(root, { js: { setAttribute: () => {}, removeAttribute: () => {} } });
}
