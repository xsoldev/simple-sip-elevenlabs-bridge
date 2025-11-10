# Simple SIP to ElevenLabs Bridge

Lightweight SIP bridge that connects phone calls to ElevenLabs Conversational AI.

## Features

- Lightweight Node.js + Drachtio SIP server
- Direct WebSocket connection to ElevenLabs API
- RTP audio bridging
- Docker-based deployment
- Business model protection (hides AI provider from SIP trunk)

## Architecture

```
Phone Call → SIP Trunk → Drachtio SIP Server → Node.js Bridge → ElevenLabs API
```

## Deployment

### Using Docker Compose

```bash
docker-compose up -d
```

### Configuration

Set these environment variables in `docker-compose.yml`:

- `ELEVENLABS_API_KEY` - Your ElevenLabs API key
- `ELEVENLABS_AGENT_ID` - Your ElevenLabs agent ID
- `PUBLIC_IP` - Your server's public IP address
- `RTP_PORT` - RTP port for audio (default: 10000)

## Ports

- `5060/udp` - SIP signaling
- `9022/tcp` - Drachtio control port
- `10000-10100/udp` - RTP audio ports

## Usage

Point your SIP trunk to: `YOUR_SERVER_IP:5060`

## Monitoring

View logs:
```bash
docker logs sip-bridge --follow
```

Check status:
```bash
docker ps
```
