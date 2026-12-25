# Development image for the Circle frontend
FROM node:22-slim
RUN npm install -g pnpm@12.30.1
ENV CI=true pnpm_config_store_dir=/app/node_modules/.pnpm-store
WORKDIR /app
# install at start-up so dependency changes are picked up without rebuilding
CMD ["sh", "-c", "pnpm install --frozen-lockfile && pnpm dev --host 0.0.0.0"]
