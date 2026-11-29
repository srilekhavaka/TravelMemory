FROM node:20-alpine
ENV NODE_ENV=production
WORKDIR /app

# exact versions from package-lock.json, no dev tools (nodemon)
COPY package*.json ./
RUN npm ci --omit=dev \
    && npm cache clean --force \
    && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

COPY . .
RUN mkdir -p /app/uploads && chown -R node:node /app/uploads
USER node
EXPOSE 3001
CMD ["node", "index.js"]
