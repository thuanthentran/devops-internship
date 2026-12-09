FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build


FROM nginxinc/nginx-unprivileged:alpine3.24 AS runner
USER root
RUN apk upgrade --no-cache
COPY --chown=nginx:root --from=build /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
USER nginx
EXPOSE 8080

