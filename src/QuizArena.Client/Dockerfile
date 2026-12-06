FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY index.html tsconfig.json vite.config.ts ./
COPY src ./src
ARG VITE_OIDC_URL
RUN test -n "$VITE_OIDC_URL" && VITE_AZURE_HOSTED=true VITE_OIDC_URL="$VITE_OIDC_URL" npm run build

FROM nginx:stable-alpine
ENV NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1
COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 8080
