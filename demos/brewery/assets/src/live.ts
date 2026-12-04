// The entry of the LiveView pages (the sign in, the register, the reset of a
// password): the LiveView socket and the theme (assets/live.js, live.css).

import 'phoenix_html';
import { Socket } from 'phoenix';
import { LiveSocket } from 'phoenix_live_view';
import './styles/layers.css';
// The colors of the auth pages are the tokens of Brewery's design.
import '~/design/css/tokens.css';
import './styles/theme.css';
import './styles/base.css';
import './styles/auth.css';

const csrfToken = document.querySelector<HTMLMetaElement>("meta[name='csrf-token']")?.content;
const liveSocket = new LiveSocket('/live', Socket, { params: { _csrf_token: csrfToken } });
liveSocket.connect();
(window as unknown as { liveSocket: LiveSocket }).liveSocket = liveSocket;
