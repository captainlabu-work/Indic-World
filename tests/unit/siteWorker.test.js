// Site Worker (site-worker/index.js): it only runs for requests that match no file and aren't
// a browser page load. Missing build files must get an uncached 404; anything else gets the
// app page.
import { describe, expect, it, vi } from 'vitest';
import siteWorker from '../../site-worker/index.js';

const makeEnv = () => ({
  ASSETS: {
    fetch: vi.fn(async () => new Response('<div id="root"></div>', {
      status: 200,
      headers: { 'Content-Type': 'text/html; charset=utf-8' },
    })),
  },
});

describe('site Worker', () => {
  it('returns an uncached 404 for a missing build file', async () => {
    const env = makeEnv();
    const res = await siteWorker.fetch(new Request('https://indic.world/assets/Admin-OLDBUILD.js'), env);
    expect(res.status).toBe(404);
    expect(res.headers.get('Cache-Control')).toBe('no-store');
    expect(res.headers.get('Content-Type')).toMatch(/^text\/plain/);
    expect(env.ASSETS.fetch).not.toHaveBeenCalled();
  });

  it('serves the app page for app routes requested without browser page-load headers', async () => {
    const env = makeEnv();
    const res = await siteWorker.fetch(
      new Request('https://indic.world/article/abc123?ref=x', { headers: { 'User-Agent': 'link-preview-bot' } }),
      env,
    );
    expect(res.status).toBe(200);
    expect(await res.text()).toContain('id="root"');
    const forwarded = env.ASSETS.fetch.mock.calls[0][0];
    expect(new URL(forwarded.url).pathname).toBe('/');
    expect(forwarded.headers.get('User-Agent')).toBe('link-preview-bot');
  });

  it('only treats the /assets/ folder as build files', async () => {
    const env = makeEnv();
    const res = await siteWorker.fetch(new Request('https://indic.world/author/assets-team'), env);
    expect(res.status).toBe(200);
    expect(env.ASSETS.fetch).toHaveBeenCalledTimes(1);
  });
});
