# Aotia website

Next.js App Router, TypeScript, English `/en` and Chinese `/zh` pages. Requires a Node.js version supported by the pinned Next.js version (Node 22+ recommended).

```sh
npm ci
cp .env.example .env.local
npm run dev
```

Use `npm run typecheck` and `npm run build` to validate changes. For static hosting use `STATIC_EXPORT=1 npm run build`; output is `out/`.

All committed configuration is an example. Set your own `SITE_URL`, download and checkout URLs, contact address and optional GA4 measurement ID. `CHECKOUT_ENVIRONMENT` defaults to `sandbox`; set it to `production` only for a verified live integration. Blank URLs keep the corresponding actions unavailable. GA4 is optional and consent-controlled; anonymous aggregate metrics use the separate collector. No secret keys belong in browser environment variables.

The supplied images show synthetic/sample product demonstrations. Price and promotional copy reflect the Aotia website snapshot and should be reviewed before publishing your own site. See the root README for the difference between source licensing and official paid distribution.
