# syntax=docker/dockerfile:1
# The base image is pinned by digest: the tag moves, the digest does not.
# Dependabot proposes the new one.

# --- build stage: install production dependencies only -----------------------
FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS deps
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm ci --omit=dev

# --- runtime stage -----------------------------------------------------------
FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS runtime
ENV NODE_ENV=production \
    PORT=3000
WORKDIR /app

# CVE-2026-124747 (HIGH): fixed by Alpine in busybox 1.38.0-r12, not yet in the
# base image. Remove once the pinned digest ships it.
RUN apk upgrade --no-cache busybox busybox-binsh ssl_client

# node:alpine ships an unprivileged "node" user (uid 1000). Running as it is what
# lets the Rollout use runAsNonRoot + readOnlyRootFilesystem without extra setup.
COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src

# npm/npx are build-time tools. Keeping them in the runtime image drags in their
# own dependency tree (sigstore, picomatch, ...) which is pure vulnerability
# surface for a container that only ever runs `node src/app.js` -- and it is what
# made the first Trivy run fail on packages the application does not even use.
# Must run while still root, before switching to the unprivileged user.
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

USER node
EXPOSE 3000

# The image is identical for v1/v2/v3: behaviour is driven by APP_VERSION and
# FAIL_RATE, which the GitOps manifests set. Versions still get distinct tags so
# `kind load` and Rollouts can tell them apart.
CMD ["node", "src/app.js"]
