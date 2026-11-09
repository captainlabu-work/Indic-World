import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App.jsx'

// After a new deploy, a page left open still points at the previous build's files,
// so opening a page that hasn't been loaded yet fails. Reload once to get the new
// build (at most once a minute, so a genuinely missing file can't cause a reload loop).
window.addEventListener('vite:preloadError', (event) => {
  const last = Number(sessionStorage.getItem('indic-reloaded-at') || 0);
  if (Date.now() - last > 60000) {
    sessionStorage.setItem('indic-reloaded-at', String(Date.now()));
    event.preventDefault();
    window.location.reload();
  }
});

createRoot(document.getElementById('root')).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
