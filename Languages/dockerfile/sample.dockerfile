# syntax=docker/dockerfile:1
# A sample of Dockerfile, for the tests.
ARG NODE_VERSION=22
ARG REGISTRY="registry.example.com"

FROM --platform=$BUILDPLATFORM node:${NODE_VERSION}-alpine AS build
WORKDIR /app
COPY --chown=node:node package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit && \
    # Only what the build needs.
    npm run build -- --out "dist/${TARGET:-web}"

RUN <<EOF
set -eux
for shape in circle square; do
  echo "$shape" >> /app/dist/shapes.txt
done
EOF

FROM ${REGISTRY}/base/nginx:1.27@sha256:4c0fdaa8b6341bfdeca5f18f7837462c80cff90527ee35ef185571e1c327beac
MAINTAINER orders team
LABEL org.opencontainers.image.title="Orders" \
      version=1.4.2 \
      "com.example.note"='A sample'
ENV NODE_ENV=production PORT=8080 GREETING="hello \"$USER\""
ENV LEGACY_PATH /opt/orders
COPY --from=build --chmod=755 /app/dist /usr/share/nginx/html
ADD https://example.com/orders.tar.gz /tmp/
COPY <<-CONF /etc/nginx/conf.d/orders.conf
	server { listen 8080; }
	CONF
EXPOSE 8080 443/tcp 53/udp $PORT
VOLUME ["/var/cache", "/var/log"]
USER nginx:nginx
SHELL ["/bin/sh", "-c"]
STOPSIGNAL SIGQUIT
ONBUILD RUN echo "building on this image"
HEALTHCHECK --interval=30s --retries=3 CMD wget -qO- http://localhost:8080/ || exit 1
ENTRYPOINT ["/docker-entrypoint.sh"]
CMD nginx -g 'daemon off;'

FROM scratch AS extras
ARG FIRST=1 SECOND="two"
COPY --link --from=build /app/dist /dist
ENV MODE=fast \
  # A comment between two settings.
  LEVEL=2
