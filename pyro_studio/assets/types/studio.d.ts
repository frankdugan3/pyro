// Ambient types of the Studio browser code: the globals that the Phoenix and
// LiveView browser builds and preview.ts set, and the capture APIs that
// lib.dom does not have yet.
// Only what the Studio code uses; no npm packages.

/** A LiveView hook as LiveView calls it: `this` is the hook instance. */
interface StudioViewHook<E extends HTMLElement = HTMLElement> {
  el: E;
  pushEvent(event: string, payload: Record<string, unknown>, onReply?: (reply: unknown) => void): void;
  handleEvent<T = Record<string, unknown>>(event: string, callback: (payload: T) => void): void;
}

/** The lifecycle callbacks of a hook object. */
interface StudioHookCallbacks {
  mounted?(): void;
  updated?(): void;
  destroyed?(): void;
  reconnected?(): void;
}

interface StudioLiveSocket {
  connect(): void;
}

interface Window {
  // `phoenix.min.js` and `phoenix_live_view.min.js`, loaded before app.js.
  // The LiveSocket options are LiveView's own, untyped here.
  Phoenix: { Socket: unknown };
  LiveView: { LiveSocket: new (path: string, socket: unknown, options: Record<string, unknown>) => StudioLiveSocket };
  liveSocket: StudioLiveSocket;
  // Set by preview.ts, the classic script of every preview page.
  __pyroErrors: string[];
  __pyroPost: (message: Record<string, unknown>) => void;
  // axe-core, which the preview client loads only while an a11y audit runs.
  axe?: StudioAxe;
  // Element Capture and Region Capture (Chromium).
  RestrictionTarget: { fromElement(el: Element): Promise<StudioCaptureTarget> };
  CropTarget: { fromElement(el: Element): Promise<StudioCaptureTarget> };
  ImageCapture: new (track: MediaStreamTrack) => { grabFrame(): Promise<ImageBitmap> };
}

/** The part of the axe-core API that the preview client calls. */
interface StudioAxe {
  version: string;
  run(context: Element, options: Record<string, unknown>): Promise<import("../studio/a11y-core.js").AxeResults>;
}

/** A RestrictionTarget or CropTarget. */
interface StudioCaptureTarget {
  readonly __captureTarget?: never;
}

/** The capture track methods of Element Capture and Region Capture. */
interface MediaStreamTrack {
  restrictTo?(target: StudioCaptureTarget | null): Promise<void>;
  cropTo?(target: StudioCaptureTarget | null): Promise<void>;
}

/** Display surface options that lib.dom does not list. */
interface DisplayMediaStreamOptions {
  preferCurrentTab?: boolean;
  selfBrowserSurface?: "include" | "exclude";
  surfaceSwitching?: "include" | "exclude";
}
