# Fretlight website

The marketing and download site is a standalone Next.js App Router project. It exports static files and doesn’t need a database, backend, or environment variables. APKs are hosted on GitHub Releases.

## Local preview

Use Node.js 24 and run these commands from `website/`:

```sh
npm ci
npm run dev
```

Open `http://localhost:3000`. Run `npm run build` to generate a production build in `out/`.

## Deploy on Vercel

1. Push the `website/` folder to the Fretlight repository.
2. In Vercel, import `kinshuk8/guitar-buddy` from GitHub and set **Root Directory** to `website`.
3. Keep the **Next.js** preset and default build/output settings, and use Node.js **24.x**. No environment variables are required.
4. Select **Deploy** and use the assigned `vercel.app` URL. No custom domain is needed. Hobby is intended for personal, non-commercial use.

## Update release assets

Change `version` and the displayed APK size in `app/page.tsx` after publishing a new Universal APK. The releases list stays available separately for other builds and checksums. The JPEGs in `public/` are resized copies of the matching `docs/screenshots/` originals. The website font is a self-hosted Latin subset of the app’s Inter variable font, with its license in `app/fonts/`.
