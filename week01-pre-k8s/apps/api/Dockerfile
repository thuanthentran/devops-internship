FROM node:22-alpine
# Vá gói hệ điều hành mà base image chưa kịp build lại (cổng Trivy trong CI).
RUN apk upgrade --no-cache
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx
COPY . .
EXPOSE 3000
ENV NODE_ENV=production
USER node
CMD ["node", "src/index.js"]