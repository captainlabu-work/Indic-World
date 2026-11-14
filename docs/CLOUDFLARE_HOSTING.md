# Moving hosting from Vercel to Cloudflare Workers

indic.world will be served by a Cloudflare Worker with static assets, configured in
[`wrangler.jsonc`](../wrangler.jsonc). Cloudflare already runs the DNS, so the switch is
a DNS change inside your own Cloudflare account.

**Already in the repository:**
- `wrangler.jsonc` — serves `dist/` with a fallback to `index.html` for app routes, plus branch
  previews.
- `site-worker/index.js` — a few lines that run only when a request matches no file and isn't a
  browser page load. They give missing `/assets/*` files a real, uncached 404. Without them, a
  stale script request would get the app page, cached for a year.
- `.nvmrc` — Node 22.
- `public/_headers` — HSTS, nosniff, frame protection, Content-Security-Policy, and caching.
- Firebase Analytics has been removed; Cloudflare Web Analytics replaces it (step 1).

Do the steps in order. Steps 1–4 don't change what visitors see. Step 6 is the actual switch.

---

## 1. Turn on Cloudflare Web Analytics (before anything else)

1. Cloudflare dashboard → **Analytics & Logs → Web Analytics → Add a site**.
2. Choose **indic.world**. Because it's proxied, Cloudflare uses the **automatic setup** and adds
   its small beacon script to your pages. No code is needed.
3. Check it's there. Cloudflare only adds the script when the request asks for a web page, so
   the `Accept` header is needed; plain `curl` shows 0 even when it's working:
   ```bash
   curl -s -H "Accept: text/html" https://indic.world/ | grep -c cloudflareinsights   # expect 1
   ```

Doing this first means there's no gap in visitor stats once Firebase Analytics is gone.
Old Firebase Analytics data stays in the Firebase / Google Analytics console.

## 2. Put this branch on `main`

Merge `chore/cloudflare-hosting` into `main` and push. Vercel deploys it as usual, and the site
looks the same; Vercel ignores `wrangler.jsonc` and `_headers`. Cloudflare's build (step 3)
reads `main`, so the config must be there first.

## 3. Create the Cloudflare Worker from GitHub

1. **Create it.** Cloudflare dashboard → **Compute → Workers & Pages → Create application →
   Import a repository**. Connect GitHub and pick `captainlabu-work/Indic-World`.
2. **Fill in the settings:**

   | Setting | Value |
   |---|---|
   | Project / Worker name | `indic-world` (must match `name` in `wrangler.jsonc`, or the build fails) |
   | Production branch | `main` |
   | Build command | `npm run build` |
   | Deploy command | `npx wrangler deploy` (the default) |
   | Root directory | `/` (the default) |

3. **Add the build variables.** These are under **Settings → Build → Variables and secrets**, as
   **build** variables, because Vite bakes them into the site at build time. Copy the values
   from Vercel → Project → Settings → Environment Variables, or from your local `.env`:
   - `VITE_FIREBASE_API_KEY`
   - `VITE_FIREBASE_AUTH_DOMAIN`
   - `VITE_FIREBASE_PROJECT_ID`
   - `VITE_FIREBASE_STORAGE_BUCKET`
   - `VITE_FIREBASE_MESSAGING_SENDER_ID`
   - `VITE_FIREBASE_APP_ID`
   - `VITE_R2_UPLOAD_WORKER_URL`

   Do **not** copy `VITE_ADMIN_EMAIL` or `VITE_FIREBASE_MEASUREMENT_ID`; nothing uses them now.
   You don't need `NODE_VERSION` either, because `.nvmrc` already says 22.
4. **Rebuild if needed.** If the first build ran before the variables were saved, open
   **Deployments** and retry the build.
5. **Check the test address.** When the build succeeds, the site is live at its test address,
   **https://indic-world.indicworld.workers.dev**. indic.world still points to Vercel.
6. **Optional: branch previews.** Under **Settings → Build → Branch control**, tick **Enable
   Preview Builds**. Every other branch then gets its own preview address.

## 4. Allow the test address

These let sign-in and uploads work on the test address. indic.world itself is already allowed.

- **Firebase:** Authentication → Settings → **Authorized domains → Add domain**:
  `indic-world.indicworld.workers.dev`
- **Upload Worker:** `worker/wrangler.jsonc` already lists the address in `ALLOWED_ORIGINS`.
  Deployed on 15 Nov 2026. To deploy it again:
  ```bash
  cd worker
  npx wrangler deploy
  ```
- **R2 bucket:** R2 → `indic-world-media` → **Settings → CORS policy → Edit**. Add
  `https://indic-world.indicworld.workers.dev` to the existing `AllowedOrigins` and change nothing
  else. Done on 15 Nov 2026 with `npx wrangler r2 bucket cors set`. To see the current rules:
  `npx wrangler r2 bucket cors list indic-world-media`. The complete policy, with the test
  address added, is:
  ```json
  [
    {
      "AllowedOrigins": [
        "https://indic.world",
        "https://www.indic.world",
        "https://indic-world.indicworld.workers.dev",
        "http://localhost:3000",
        "http://localhost:5173",
        "http://localhost:5174"
      ],
      "AllowedMethods": ["GET", "PUT", "POST", "HEAD"],
      "AllowedHeaders": ["*"],
      "ExposeHeaders": ["ETag"],
      "MaxAgeSeconds": 3600
    }
  ]
  ```

## 5. Test on https://indic-world.indicworld.workers.dev

Uploads, approvals and subscriptions here change the **real** site's data, because it's the same
Firebase project.

- [ ] **Refreshing deep links works.** Open `/about`, `/article/<a story id>` and `/motion/<a video id>`
      and press reload on each. The page should come back, not a 404.
- [ ] **Logged out:**
  - homepage sections (cover, The Latest, Top Picks, Staff Picks, Explore tiles);
  - the Word / Lens / Motion pages and an author page;
  - search.
- [ ] **Sign in** with email and password, and with Google.
- [ ] **Admin:** counters, tabs, Users, approve/feedback.
- [ ] **Uploads:**
  - an image and a thumbnail in the editor;
  - a short MP4 in Motion;
  - a profile photo in Settings (that one still goes to Firebase Storage).
- [ ] **Video:** playback on an older (Firebase-hosted) film and a newer (R2) film.
- [ ] **Browser console** (F12 → Console): no red "Content Security Policy" errors on these
      pages.
- [ ] **Headers compared with production:**
  ```bash
  curl -sI https://indic.world/ | grep -iE "strict-transport|x-vercel-id|content-security"
  curl -sI https://indic-world.indicworld.workers.dev/ | grep -iE "strict-transport|x-vercel-id|content-security|x-frame|nosniff"
  ```
  Expect:
  - the same `strict-transport-security: max-age=63072000` on both;
  - the new security headers on the workers.dev address;
  - no `x-vercel-id` on the workers.dev address.
- [ ] **Missing build files get a real 404:**
  ```bash
  curl -sI https://indic-world.indicworld.workers.dev/assets/nope.js | grep -iE "^HTTP|cache-control"   # 404, no-store
  ```

## 6. Switch indic.world to Cloudflare

Choose a quiet time. Each hostname takes about a minute.

1. **Save the current DNS records**, so you can roll back. DNS → Records → **Import and Export →
   Export**. Keep the file, and note the records for `indic.world` and `www` (type, target,
   proxied).
2. **www first.** Worker `indic-world` → Settings → **Domains & Routes → Add → Custom domain →
   `www.indic.world`**. If Cloudflare says a record already exists, delete the old `www` record
   (the one pointing at Vercel) in DNS, then add the custom domain. Check it:
   ```bash
   curl -sI https://www.indic.world/ | grep -iE "^HTTP|x-vercel-id"   # 200, and no x-vercel-id
   ```
   Then open www.indic.world in a browser and click around.
3. **Then the bare domain**, `indic.world`, the same way.
4. **Pick one main address.** I recommend `indic.world`, the version used in links and by
   the upload Worker. Rules → **Redirect Rules → Create rule**:
   - When the incoming request's **Hostname equals `www.indic.world`**;
   - then **Dynamic** redirect to the expression
     `concat("https://indic.world", http.request.uri.path)`;
   - status code **301**, with **Preserve query string** ticked.
5. **Confirm Vercel is out of the path:**
   ```bash
   curl -sI https://indic.world/ | grep -iE "^HTTP|x-vercel-id|server"   # 200, server: cloudflare, no x-vercel-id
   curl -sI https://www.indic.world/some/page | grep -iE "^HTTP|location"   # 301 -> https://indic.world/some/page
   curl -s -H "Accept: text/html" https://indic.world/ | grep -c cloudflareinsights   # 1 (Web Analytics still injected)
   ```
6. **Run the step 5 checklist again** on https://indic.world, including Google sign-in and one
   upload.
7. **Stop Vercel deploying**, but keep it. Vercel → Project → Settings → **Git → Disconnect**.
   Keep the project for **14 days** as a fallback.

## 7. If something goes wrong

1. Worker → Settings → Domains & Routes: **remove** the `indic.world` / `www.indic.world` custom
   domains.
2. DNS: re-create the old records from the export file in step 6.1, with the same type, target
   and proxy setting. Vercel still has the domains configured, so it serves the site again
   within about a minute.
3. If you'd already disconnected Vercel's Git, reconnect it, or redeploy the last production
   deployment from the Vercel dashboard.

## 8. After 14 days without problems

- **Vercel:** Project → Settings → Advanced → **Delete project**.
- **Repository:**
  - delete `vercel.json` and the `.vercel` line in `.gitignore`;
  - change the GitHub repository "Website" link (it still says indic-world.vercel.app) to
    `https://indic.world`.
- **Optional — retire the test address:**
  - set `"workers_dev": false` in `wrangler.jsonc`;
  - remove `indic-world.indicworld.workers.dev` from Firebase authorized domains, the upload
    Worker's `ALLOWED_ORIGINS` and the R2 CORS policy.

## Later: per-story link previews

The site Worker (`site-worker/index.js`) can also run first on chosen paths, while every other
request stays a free static file. A future change can add
`"run_worker_first": ["/article/*", "/motion/*"]` under `"assets"`, and use `HTMLRewriter` to put
each story's title, description and image into the page's Open Graph tags. Only those page views
count as Worker requests: 100,000 a day on the free plan.

Today the Worker runs only for requests that match no file and aren't a browser page load: stale
build files, bots and link-preview fetchers. Those are a small share of traffic.

## Notes

- **Security policy:** if a new feature loads something from another domain (Phase 4 adds
  Bunny Stream, for example), add that domain to the Content-Security-Policy in
  `public/_headers`. Otherwise the browser blocks it, and the console shows a red
  "Content Security Policy" error.
- **Test story warning:** a story containing `onerror=`/`onload=` attributes makes Chrome log a
  CSP warning while the sanitizer reads it. The code never runs. Stories written in the editor
  never contain those attributes.
