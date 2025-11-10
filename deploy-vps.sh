#!/bin/bash
# Simple SIP Bridge Deployment Script
# Copy and paste this entire script into your VPS VNC console

echo "🚀 Deploying Simple SIP-ElevenLabs Bridge..."

# Create project directory
mkdir -p /root/simple-sip-bridge
cd /root/simple-sip-bridge

# Create package.json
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
  }
}
EOF

# Create server.js
cat > server.js <<'ENDOFFILE'
require('dotenv').config();
const Srf = require('drachtio-srf');
const WebSocket = require('ws');

const srf = new Srf();
const ELEVENLABS_API_KEY = process.env.ELEVENLABS_API_KEY;
const ELEVENLABS_AGENT_ID = process.env.ELEVENLABS_AGENT_ID;

if (!ELEVENLABS_API_KEY || !ELEVENLABS_AGENT_ID) {
  console.error('❌ Missing ELEVENLABS_API_KEY or ELEVENLABS_AGENT_ID');
  process.exit(1);
}

srf.connect({
  host: process.env.DRACHTIO_HOST || 'drachtio',
  port: process.env.DRACHTIO_PORT || 9022,
  secret: process.env.DRACHTIO_SECRET || 'cymru'
});

srf.on('connect', (err, hostport) => {
  console.log(`✅ Connected to Drachtio server at ${hostport}`);
  console.log(`📡 Ready to accept SIP calls for Agent: ${ELEVENLABS_AGENT_ID}`);
});

srf.on('error', (err) => {
  console.error('❌ Drachtio connection error:', err.message);
});

srf.invite(async (req, res) => {
  console.log(`📞 Incoming call from ${req.get('From')}`);

  try {
    const { endpoint, dialog } = await srf.createUAS(req, res, {
      localSdp: await generateSdp()
    });

    console.log('✅ Call answered, connecting to ElevenLabs...');
    const elevenLabsWs = await connectToElevenLabs();
    await bridgeAudio(endpoint, elevenLabsWs, dialog);

  } catch (err) {
    console.error('❌ Call handling error:', err.message);
    res.send(500);
  }
});

async function connectToElevenLabs() {
  return new Promise((resolve, reject) => {
    const wsUrl = `wss://api.elevenlabs.io/v1/convai/conversation?agent_id=${ELEVENLABS_AGENT_ID}`;

    const ws = new WebSocket(wsUrl, {
      headers: {
        'xi-api-key': ELEVENLABS_API_KEY
      }
    });

    ws.on('open', () => {
      console.log('✅ Connected to ElevenLabs API');

      ws.send(JSON.stringify({
        type: 'conversation_initiation',
        conversation_id: `call_${Date.now()}`
      }));

      resolve(ws);
    });

    ws.on('error', (err) => {
      console.error('❌ ElevenLabs WebSocket error:', err.message);
      reject(err);
    });

    setTimeout(() => reject(new Error('Connection timeout')), 10000);
  });
}

async function bridgeAudio(endpoint, elevenLabsWs, dialog) {
  console.log('🔄 Bridging audio...');

  const remoteSdp = endpoint.remote.sdp;
  const rtpMatch = remoteSdp.match(/m=audio (\d+)/);
  const remoteRtpPort = rtpMatch ? parseInt(rtpMatch[1]) : null;

  console.log(`📡 Remote RTP port: ${remoteRtpPort}`);

  const dgram = require('dgram');
  const rtpSocket = dgram.createSocket('udp4');
  const LOCAL_RTP_PORT = process.env.RTP_PORT || 10000;

  rtpSocket.bind(LOCAL_RTP_PORT);

  rtpSocket.on('message', (msg) => {
    if (msg.length > 12) {
      const rtpPayload = msg.slice(12);
      const audioBase64 = rtpPayload.toString('base64');

      if (elevenLabsWs.readyState === WebSocket.OPEN) {
        elevenLabsWs.send(JSON.stringify({
          type: 'audio',
          audio: audioBase64
        }));
      }
    }
  });

  elevenLabsWs.on('message', (data) => {
    try {
      const message = JSON.parse(data);

      if (message.type === 'audio' && message.audio) {
        const audioBuffer = Buffer.from(message.audio, 'base64');
        const rtpPacket = createRtpPacket(audioBuffer);
        const remoteAddr = endpoint.remote.address;
        rtpSocket.send(rtpPacket, remoteRtpPort, remoteAddr);

      } else if (message.type === 'transcript') {
        console.log(`👤 User: ${message.text}`);
      } else if (message.type === 'response') {
        console.log(`🤖 Agent: ${message.text}`);
      }
    } catch (err) {
      // Ignore parsing errors
    }
  });

  dialog.on('destroy', () => {
    console.log('📵 Call ended');
    rtpSocket.close();
    if (elevenLabsWs.readyState === WebSocket.OPEN) {
      elevenLabsWs.close();
    }
    endpoint.destroy();
  });
}

let rtpSequence = 0;
let rtpTimestamp = 0;

function createRtpPacket(payload) {
  const header = Buffer.alloc(12);
  header[0] = 0x80;
  header[1] = 0x00;
  header.writeUInt16BE(rtpSequence++, 2);
  header.writeUInt32BE(rtpTimestamp, 4);
  rtpTimestamp += 160;
  header.writeUInt32BE(0x12345678, 8);
  return Buffer.concat([header, payload]);
}

async function generateSdp() {
  return `v=0
o=- ${Date.now()} ${Date.now()} IN IP4 ${process.env.PUBLIC_IP || '0.0.0.0'}
s=ElevenLabs Bridge
c=IN IP4 ${process.env.PUBLIC_IP || '0.0.0.0'}
t=0 0
m=audio ${process.env.RTP_PORT || 10000} RTP/AVP 0
a=rtpmap:0 PCMU/8000
a=sendrecv`;
}

console.log('🎙️  Simple SIP-ElevenLabs Bridge starting...');
console.log(`📡 Agent ID: ${ELEVENLABS_AGENT_ID}`);
ENDOFFILE

# Create docker-compose.yml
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
    logging:
      driver: "json-file"
      options:
        max-size: "5m"
        max-file: "2"

networks:
  sipnet:
    driver: bridge
EOF

echo "✅ Files created successfully!"
echo ""
echo "📦 Starting containers..."
docker-compose up -d

echo ""
echo "⏳ Waiting for containers to start..."
sleep 5

echo ""
echo "📊 Container status:"
docker ps --filter "name=drachtio" --filter "name=sip-bridge"

echo ""
echo "📋 SIP Bridge logs:"
docker logs sip-bridge --tail 20

echo ""
echo "✅ Deployment complete!"
echo ""
echo "📞 Configure NativeTalk to route calls to: 151.245.32.122:5060"
echo ""
echo "🔍 View logs: docker logs sip-bridge --follow"
echo "🔄 Restart: docker-compose restart"
echo "🛑 Stop: docker-compose down"
