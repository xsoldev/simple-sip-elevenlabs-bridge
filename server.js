/**
 * Simple SIP to ElevenLabs Bridge
 * Lightweight alternative to Asterisk B2BUA
 */

require('dotenv').config();
const Srf = require('drachtio-srf');
const WebSocket = require('ws');
const { exec } = require('child_process');

const srf = new Srf();
const ELEVENLABS_API_KEY = process.env.ELEVENLABS_API_KEY;
const ELEVENLABS_AGENT_ID = process.env.ELEVENLABS_AGENT_ID;

// Validate config
if (!ELEVENLABS_API_KEY || !ELEVENLABS_AGENT_ID) {
  console.error('❌ Missing ELEVENLABS_API_KEY or ELEVENLABS_AGENT_ID');
  process.exit(1);
}

// Connect to Drachtio server (runs as sidecar)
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

// Handle incoming SIP calls
srf.invite(async (req, res) => {
  console.log(`📞 Incoming call from ${req.get('From')}`);

  try {
    // Answer the call
    const { endpoint, dialog } = await srf.createUAS(req, res, {
      localSdp: await generateSdp()
    });

    console.log('✅ Call answered, connecting to ElevenLabs...');

    // Connect to ElevenLabs
    const elevenLabsWs = await connectToElevenLabs();

    // Bridge audio between SIP call and ElevenLabs
    await bridgeAudio(endpoint, elevenLabsWs, dialog);

  } catch (err) {
    console.error('❌ Call handling error:', err.message);
    res.send(500);
  }
});

/**
 * Connect to ElevenLabs Conversational AI
 */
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

/**
 * Bridge audio between SIP endpoint and ElevenLabs
 */
async function bridgeAudio(endpoint, elevenLabsWs, dialog) {
  console.log('🔄 Bridging audio...');

  // Get remote SDP to find RTP port
  const remoteSdp = endpoint.remote.sdp;
  const rtpMatch = remoteSdp.match(/m=audio (\d+)/);
  const remoteRtpPort = rtpMatch ? parseInt(rtpMatch[1]) : null;

  console.log(`📡 Remote RTP port: ${remoteRtpPort}`);

  // Create RTP receiver for incoming audio from caller
  const dgram = require('dgram');
  const rtpSocket = dgram.createSocket('udp4');
  const LOCAL_RTP_PORT = process.env.RTP_PORT || 10000;

  rtpSocket.bind(LOCAL_RTP_PORT);

  rtpSocket.on('message', (msg) => {
    // RTP packet received from SIP endpoint
    // RTP header is 12 bytes, payload starts after
    if (msg.length > 12) {
      const rtpPayload = msg.slice(12); // Skip RTP header

      // Convert PCMU to base64 and send to ElevenLabs
      // ElevenLabs expects PCM16 audio in base64
      const audioBase64 = rtpPayload.toString('base64');

      if (elevenLabsWs.readyState === WebSocket.OPEN) {
        elevenLabsWs.send(JSON.stringify({
          type: 'audio',
          audio: audioBase64
        }));
      }
    }
  });

  // Handle messages from ElevenLabs
  elevenLabsWs.on('message', (data) => {
    try {
      const message = JSON.parse(data);

      if (message.type === 'audio' && message.audio) {
        // Receive audio from ElevenLabs and send as RTP to caller
        const audioBuffer = Buffer.from(message.audio, 'base64');

        // Create RTP packet (simplified - just wrap in basic RTP header)
        const rtpPacket = createRtpPacket(audioBuffer);

        // Send RTP packet back to endpoint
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

  // Handle call end
  dialog.on('destroy', () => {
    console.log('📵 Call ended');
    rtpSocket.close();
    if (elevenLabsWs.readyState === WebSocket.OPEN) {
      elevenLabsWs.close();
    }
    endpoint.destroy();
  });
}

/**
 * Create basic RTP packet
 */
let rtpSequence = 0;
let rtpTimestamp = 0;

function createRtpPacket(payload) {
  const header = Buffer.alloc(12);

  // RTP version 2, no padding, no extension, no CSRC
  header[0] = 0x80;

  // Payload type 0 (PCMU)
  header[1] = 0x00;

  // Sequence number
  header.writeUInt16BE(rtpSequence++, 2);

  // Timestamp
  header.writeUInt32BE(rtpTimestamp, 4);
  rtpTimestamp += 160; // 20ms of 8kHz audio

  // SSRC (random)
  header.writeUInt32BE(0x12345678, 8);

  return Buffer.concat([header, payload]);
}

/**
 * Generate SDP for answering call
 */
async function generateSdp() {
  // Simple SDP offering ulaw audio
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
