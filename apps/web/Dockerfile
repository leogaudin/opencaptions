# OpenCaptions web, multi-stage Dockerfile producing a static-served SPA.
# Preview assets: the caption engine compiled to WebAssembly, plus its fonts.
# Builder: vite build. Runtime: nginx serving /usr/share/nginx/html.
#
# Needs the engine as a named build context, and the demo site (target demo-site) the blog too:
#   docker build --build-context engine=apps/engine apps/web
#   docker build --build-context engine=apps/engine --build-context blog=apps/blog --target demo-site ...

# Both build stages run on the machine that builds, whatever the image is for: what they make
# (WebAssembly, a script bundle) is the same for every architecture, so a multi-arch build
# does not run them again under emulation.
FROM --platform=$BUILDPLATFORM rust:1.99-slim-bookworm AS wasm
RUN rustup target add wasm32-unknown-unknown
WORKDIR /src
COPY --from=engine Cargo.toml Cargo.lock ./
COPY --from=engine transcript/Cargo.toml transcript/
# Dependencies first, against empty crates (they change rarely; the engine's code does).
RUN mkdir src transcript/src && touch src/lib.rs transcript/src/lib.rs \
 && cargo build --release --locked --lib --target wasm32-unknown-unknown \
 && rm -rf src transcript/src
COPY --from=engine src src
COPY --from=engine transcript/src transcript/src
COPY --from=engine fonts fonts
RUN touch src/lib.rs transcript/src/lib.rs
# Same files in the same order as the server's load_fonts, so glyph fallback
# picks the same face in the preview as in the export. The script faces (NotoSans*, the files the
# engine lists as such) are listed apart: the browser fetches them when a caption needs one.
RUN cargo build --release --locked --lib --target wasm32-unknown-unknown \
 && mkdir /out \
 && cp target/wasm32-unknown-unknown/release/opencaptions_engine.wasm /out/ \
 && cp -r fonts /out/fonts \
 && (cd fonts && ls_fonts() { LC_ALL=C ls | grep -iE '\.(ttf|otf)$'; } \
    && list() { sed 's/.*/"&"/' | paste -sd, -; } \
    && printf '{"fonts":[%s],"scripts":[%s]}' "$(ls_fonts | grep -v '^NotoSans' | list)" "$(ls_fonts | grep '^NotoSans' | list)") > /out/fonts.json

# `make engine-wasm` exports this stage into public/engine for `npm run dev`.
FROM scratch AS preview-assets
COPY --from=wasm /out /

FROM --platform=$BUILDPLATFORM node:26-bookworm-slim AS builder
WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY . .
COPY --from=preview-assets / public/engine/
RUN npm run build

# The public demo (opencaptions.app): static files for a Cloudflare Worker, not part of the image.
# `docker build --target demo-site -o apps/web/dist-demo ...` (make demo) exports them.
FROM builder AS demo-build
COPY --from=preview-assets / demo-public/engine/
RUN npm run build:demo

# The blog (opencaptions.app/blog/): apps/blog, an Astro site, as the named context `blog`. It is
# laid out as in the repository, because its figures read the engine's test data and the app's
# presets from there, the same commit as the engine the site serves them with, and its link cards
# are drawn with the engine's fonts and the site's icon.
FROM --platform=$BUILDPLATFORM node:26-bookworm-slim AS blog-build
WORKDIR /repo/apps/blog
COPY --from=blog package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
ENV ASTRO_TELEMETRY_DISABLED=1 ASTRO_DISABLE_UPDATE_CHECK=true
COPY --from=engine testdata /repo/apps/engine/testdata
COPY --from=engine fonts/Poppins-ExtraBold.ttf fonts/Inter.ttf /repo/apps/engine/fonts/
COPY src/lib/presets.json /repo/apps/web/src/lib/presets.json
COPY demo-public/favicon.svg /repo/apps/web/demo-public/favicon.svg
COPY --from=blog astro.config.ts tsconfig.json ./
COPY --from=blog src src
# A post with `draft: true` is left out, unless BLOG_DRAFTS=1 (make build-demo BLOG_DRAFTS=1, to read one).
ARG BLOG_DRAFTS=
ENV BLOG_DRAFTS=$BLOG_DRAFTS
RUN npm run build

FROM scratch AS demo-site
COPY --from=demo-build /app/dist-demo /
COPY --from=blog-build /repo/apps/blog/dist /blog/

FROM nginx:1.31-alpine AS runtime
# The image lags its own distro: it ships packages Alpine has already patched
# (libexpat 2.8.4 against CVE-2026-93990 at the time of writing). Upgrading here
# means a rebuild picks fixes up without waiting for a new nginx tag.
RUN apk upgrade --no-cache
COPY --from=builder /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 5173
CMD ["nginx", "-g", "daemon off;"]
