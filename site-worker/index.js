// Site Worker for indic.world (configured in ../wrangler.jsonc).
//
// Cloudflare serves the files in dist/ directly; this code only runs for requests that match
// no file AND are not a browser page load. (Browser page loads of app routes such as
// /article/abc get index.html from Cloudflare without running this code.)
//
// Why it exists: without it, a request for a missing build file (for example an old
// /assets/Admin-1a2b3c.js from a tab left open across a deploy) would get index.html with the
// one-year "immutable" cache header that public/_headers sets for /assets/*. If a later
// deploy or a rollback brought that file name back, that visitor's browser would keep using
// the cached HTML instead of the script. A plain, uncached 404 avoids that, and still lets
// the page's vite:preloadError handler (src/main.jsx) reload onto the new build.

export const NOT_FOUND_HEADERS = {
  'Content-Type': 'text/plain; charset=utf-8',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
};

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    // A build file that doesn't exist (in this deploy): a real, uncached 404.
    if (url.pathname.startsWith('/assets/')) {
      return new Response('Not found', { status: 404, headers: NOT_FOUND_HEADERS });
    }

    // Any other path, requested without browser page-load headers (link-preview bots, search
    // crawlers, curl): serve the app page, exactly as Cloudflare does for browsers.
    return env.ASSETS.fetch(new Request(new URL('/', url), request));
  },
};
