# Deploy to VPS via VNC Console

## Step 1: Copy Files to VPS

Via VNC console, create the project directory:

```bash
cd /root
mkdir -p simple-sip-bridge
cd simple-sip-bridge
```

## Step 2: Create Files

Create `docker-compose.yml`:

```bash
cat > docker-compose.yml <<'EOF'
version: '3.8'

services:
  drachtio:
    image: drachtio/drachtio-server:latest
    container_name: drachtio-server
    restart: unless-stopped
    command: drachtio --contact "sip:*:5060;transport=udp" --external-ip 151.245.32.122
    ports:
      - "5060:5060/udp"
      - "5060:5060/tcp"
      - "9022:9022"
    networks:
      - sipnet
    environment:
      - DRACHTIO_SECRET=cymru
      - SOFIA_SEARCH_DOMAINS=1

  sip-bridge:
    image: node:18-alpine
    container_name: sip-bridge
    restart: unless-stopped
    working_dir: /app
    depends_on:
      - drachtio
    environment:
      - DRACHTIO_HOST=drachtio
      - DRACHTIO_PORT=9022
      - DRACHTIO_SECRET=cymru
      - ELEVENLABS_API_KEY=sk_94cd572b9fb0d81f5b07015ef41b41654dee1fe2eddfa641
      - ELEVENLABS_AGENT_ID=agent_1901k990211tfcr9wsn12e3rdq0k
      - PUBLIC_IP=151.245.32.122
      - RTP_PORT=10000
    ports:
      - "10000-10100:10000-10100/udp"
    networks:
      - sipnet
    volumes:
      - ./package.json:/app/package.json:ro
      - ./server.js:/app/server.js:ro
    command: sh -c "npm install && node server.js"

networks:
  sipnet:
    driver: bridge
EOF
```

## Step 3: Create package.json

```bash
cat > package.json <<'EOF'
{
  "name": "simple-sip-elevenlabs-bridge",
  "version": "1.0.0",
  "description": "Lightweight SIP to ElevenLabs bridge",
  "main": "server.js",
  "dependencies": {
    "drachtio-srf": "^4.4.30",
    "ws": "^8.14.2",
    "axios": "^1.6.0",
    "dotenv": "^16.3.1"
  },
  "scripts": {
    "start": "node server.js"
  }
}
EOF
```

## Step 4: Create server.js

This is the main application file. Copy the entire content from the local server.js file.

**Easier method: Use wget to download from a temporary server**

Or manually paste the content.

## Step 5: Start the Services

```bash
docker-compose up -d
```

## Step 6: Check Status

```bash
docker ps
docker logs sip-bridge --follow
```

## Step 7: Configure NativeTalk

Point your NativeTalk DIDs (+2342014142886, +2342014142887) to:
- SIP Address: `151.245.32.122:5060`

## Troubleshooting

Check logs:
```bash
docker logs drachtio-server
docker logs sip-bridge
```

Restart services:
```bash
docker-compose restart
```

Stop services:
```bash
docker-compose down
```
