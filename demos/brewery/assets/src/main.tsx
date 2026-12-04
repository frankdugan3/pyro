// The entry of the Solid app (assets/app.js and assets/app.css).

import { render } from '@solidjs/web';
import './styles/layers.css';
// The tokens and the icons of Brewery's design (design.json, which extends
// the library's; `mix pyro.design`), and the library's components.
import '~/design/css/tokens.css';
import '@pyro/css/components.css';
import '~/design/css/icons.css';
import './styles/theme.css';
import './styles/base.css';
import './styles/app.css';
import App from './App';

render(() => <App />, document.getElementById('app')!);
