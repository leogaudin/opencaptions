# The documentation site as static files. The pages are not in this folder: they are the Markdown
# files of docs/ at the repository root, passed as a named build context:
#   docker build --build-context docs=docs --build-context blog=apps/blog --build-context engine=apps/engine \
#     --target docs-site -o apps/docs/dist apps/docs
# Each page's link card is drawn by the blog's card.ts, with the engine's fonts and the site's icon,
# laid out as in the repository.
FROM node:24-bookworm-slim AS deps
WORKDIR /repo/apps/docs
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

FROM deps AS build
# Nothing leaves the build: no telemetry.
ENV ASTRO_TELEMETRY_DISABLED=1 ASTRO_DISABLE_UPDATE_CHECK=true
COPY . .
COPY --from=docs . src/content/docs
COPY --from=blog src/lib/card.ts src/lib/card.ts
COPY --from=engine fonts/Poppins-ExtraBold.ttf fonts/Inter.ttf /repo/apps/engine/fonts/
COPY public/img/favicon.svg /repo/apps/web/demo-public/favicon.svg
RUN npm run build

# Only the static files (what the CI job uploads and the Worker serves).
FROM scratch AS docs-site
COPY --from=build /repo/apps/docs/dist /
