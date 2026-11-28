# KORA Install Engine (phase 1)

## Deploy
1. In Cloudflare R2, create private bucket `kora-ipa`. Keep public access disabled.
2. Configure a bucket lifecycle for prefixes `ipa/` and `sessions/`: expire objects after 1 day and abort incomplete multipart uploads after 1 day. This is necessary to limit storage costs. Links expire after 6 hours; physical deletion is handled by R2 lifecycle.
3. In GitHub repository Settings > Secrets and variables > Actions, add `CLOUDFLARE_ACCOUNT_ID` and scoped `CLOUDFLARE_API_TOKEN` (Worker deployment permission on your account). Never commit credentials. Run workflow "KORA Install Server" manually.
4. On the deployed Worker, add encrypted secret `KORA_UPLOAD_TOKEN` (random, at least 32 characters) before using R2 upload. No upload token is embedded in the app. Rotate if exposed. This is a single-operator server, not a multi-tenant public service.
5. Copy the deployed HTTPS base URL, verify /health, then in KORA: Cài đặt > Cài đặt IPA > server > KORA Edge. Save URL and choose semi-local. Without custom URL, the upstream behavior is retained. Local HTTP IPA links are intentionally limited to private IPv4 and port 4000–8000. iOS compatibility needs device testing.

## Storage API
Private writes, temporary capability URLs for reads. The capability URL is sensitive; do not share it publicly.
- POST /v1/uploads (Bearer token; JSON name, bundleid, version, size in bytes): returns id and partBytes.
- PUT /v1/uploads/{id}/parts/{n} (Bearer; exactly 32 MiB except last, explicit Content-Length): returns partNumber and etag. Retry the same part if needed.
- GET /v1/uploads/{id} (Bearer): returns session status.
- POST /v1/uploads/{id}/complete (Bearer; JSON {"parts":[{"partNumber":1,"etag":"..."}]} ordered): returns HTTPS manifest.
- DELETE /v1/uploads/{id} (Bearer): abort/delete.
- GET/HEAD /v1/install/{id}/manifest.plist and app.ipa: short-lived download capability with Range support.

Maximum configured size: 5 GiB (160 chunks). R2 streams payload without buffering whole IPA. Store returned ETags locally to resume upload; no iOS R2 client yet. KORA Edge and original local modes do not upload IPA to R2. Storage API only accepts files the operator has permission to distribute. No P12, private key or password is transmitted. Only signed, authorized packages can install under Apple's requirements.

## Verification
`node --test server/kora-install/worker.test.mjs` tests pure functions and authentication; actual R2 multipart and iOS installs are not tested. Worker deployment is manual and requires account secrets. No public bucket and no automatic paid provisioning.
