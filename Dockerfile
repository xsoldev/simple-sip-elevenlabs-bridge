FROM node:18-alpine

WORKDIR /app

# Copy package files
COPY package.json ./

# Install dependencies
RUN npm install

# Copy application code
COPY server.js ./

# Expose ports (not used in host network mode, but good for documentation)
EXPOSE 10000/udp

CMD ["node", "server.js"]
