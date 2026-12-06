# Indic R2 Uploader Worker

Issues short-lived presigned URLs so authenticated Indic users can upload directly to Cloudflare R2 from the browser.

## How it works

1. Browser sends `POST` to this Worker with `Authorization: Bearer <firebase-id-token>` and a JSON body `{ fileName, contentType, folder, size }`
2. Worker verifies the Firebase ID token against Firebase's public JWKS
3. Worker checks the file type and size against the folder's limits (see below) and rejects anything else
4. Worker signs a presigned `PUT` URL using R2 S3-compatible credentials (via `aws4fetch`). `Content-Type` and `Content-Length` are signed, so R2 refuses an upload whose type or size differs from what was approved
5. Returns `{ uploadUrl, publicUrl, key }` to the browser
6. Browser does `PUT` directly to `uploadUrl` — file goes to R2, no proxy
7. Browser stores `publicUrl` in Firestore

## Upload limits

| Folder | Allowed types | Max size |
|---|---|---|
| `videos` | `video/mp4`, `video/quicktime` (MOV), `video/webm` | 750 MB |
| `articles`, `thumbnails`, `content` | `image/jpeg`, `image/png`, `image/webp`, `image/avif` | 15 MB |
| `avatars` | same image types | 5 MB |

Any other folder is rejected. The same limits apply to Firebase Storage (`storage.rules`) and are checked in the web app (`src/utils/uploadLimits.js`). Unit tests: `npm test` in the repo root.

## One-time setup

### 1. Install wrangler

```powershell
cd worker
npm install
```

### 2. Log in to Cloudflare

```powershell
npx wrangler login
```

This opens a browser window to authorize wrangler to use your Cloudflare account.

### 3. Set the secrets

The Worker needs three secrets. They're encrypted by Cloudflare, and nobody can read them back, not even you.

**The two R2 keys: use the script.** Create the token in the Cloudflare dashboard: **R2 → Manage API Tokens → Create Account API token**, with **Object Read & Write** on the `indic-world-media` bucket only. Cloudflare then shows three values: a Token value, an Access Key ID and a Secret Access Key. Copy only the **Token value** (it starts with `cfat_`) and run, from the repository folder:

```powershell
powershell -ExecutionPolicy Bypass -File worker\set-r2-keys.ps1
# paste the Token value when asked, press Enter
```

The script:
- works out both keys from the Token value, as Cloudflare documents (Access Key ID = the token's id, Secret Access Key = the SHA-256 of the token value);
- stores both keys;
- prints only their lengths (32 and 64) and the secret names.

This avoids the easy mistake of pasting one of the three values into the wrong slot.

**The endpoint** only needs setting once:

```powershell
cd worker
npx wrangler secret put R2_ENDPOINT
# wait for "Enter a secret value", then paste https://<account-id>.r2.cloudflarestorage.com and press Enter
```

With `wrangler secret put`, run the command first and paste the value only when it asks for it. Never type the value after the command, and never paste keys into the *name* field in the dashboard.

### 4. Deploy

```powershell
npm run deploy
```

Output will show the Worker URL, something like:
`https://indic-r2-uploader.<your-subdomain>.workers.dev`

Copy that URL — you'll need it in the React app's `.env` file as `VITE_R2_UPLOAD_WORKER_URL`.

## Local development

```powershell
npm run dev
```

Runs the Worker locally at `http://localhost:8787`. Useful for testing the auth flow without deploying.

## Logs

```powershell
npm run tail
```

Streams live logs from the deployed Worker.

## Rotating the R2 keys

If the keys leak or get lost:
1. Create a new R2 token (see step 3).
2. Run `worker\set-r2-keys.ps1` with its Token value.
3. Check that an upload works.
4. Delete the old token under **R2 → Manage API Tokens**.

The Worker uses the new keys from the next request on.

## When uploads fail

If R2 rejects an upload, its error reply has no CORS headers. So the browser console only shows
*"blocked by CORS policy"* and the editor shows *"Failed to fetch"*.

To see R2's real reason:
1. Right-click the failing `…r2.cloudflarestorage.com/…` link in the console and copy it. It's valid for an hour.
2. Send a `PUT` to it: `curl -s -X PUT -H "Content-Type: image/png" --data-binary "" "<link>"`.

R2's reply then names the problem. For example, *"Credential access key has length 64, should be 32"* means the keys are in the wrong slots: run the script again.

The part after `X-Amz-Credential=` in the link is the Access Key ID. When the keys are set correctly, it's 32 characters long.
