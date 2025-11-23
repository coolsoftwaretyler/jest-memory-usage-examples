# Use Node.js 24 on Alpine Linux for a lightweight image
FROM node:24-alpine

# Set working directory
WORKDIR /app

# Copy the local directory into the container (including node_modules)
COPY . .

# Run diagnostics and then tests in a memory-limited cgroup
CMD ["sh", "-c", "sh scripts/run-tests.sh"]
