// The default components of the runtime: the Pyro components of
// `pyro_components`, generated as native Solid components into
// `@pyro/solid` (`mix pyro.gen`), behind thin adapters that take the
// props of the contract (`../components.ts`).
//
// An application uses them as they are (`<PyroManiacProvider>` without
// `components`), or replaces some of them:
//
//   <PyroManiacProvider components={{ ...pyroComponents, Button: MyButton }} ...>
//
// The application loads the stylesheets of the library: `css/tokens.css`
// and `css/components.css` of the output of `mix pyro.gen`.

import type { PyroComponents } from '../components';
import { baseComponents } from './base';
import { dismissToast, primsComponents, toast, toastShown, ToastHost } from './prims';
import { layoutComponents } from './layout';
import { overlaysComponents } from './overlays';
import { inputsComponents } from './inputs';
import { filtersComponents } from './filters';
import { dataComponents } from './data';
import { timeComponents } from './time';

export { dismissToast, toast, toastShown, ToastHost };

export const pyroComponents: PyroComponents = {
  ...baseComponents,
  ...primsComponents,
  ...layoutComponents,
  ...overlaysComponents,
  ...inputsComponents,
  ...filtersComponents,
  ...dataComponents,
  ...timeComponents,
  toast,
} as PyroComponents;
