# ArgonMusic Listen Together Relay

High-performance, lightweight WebSocket relay server for ArgonMusic synchronised listening sessions.

## Features
- **In-Memory Sessions with TTL**: Rooms are kept in-memory and automatically cleaned up after 10 minutes of inactivity.
- **Ultra-low Footprint**: Under 10MB RAM usage; handles hundreds of concurrent rooms effortlessly.
- **Privacy First**: Zero logs of room messages; no audio or personal user data is ever stored or proxied.
- **Rate-Limited & Size-Capped**: Per-connection rate limiting (25 msg/s) and frame size checks (< 32KB).
- **Automatic Host Migration**: Seamlessly promotes the next peer to Host if the original host leaves.

## Local Development
```bash
cargo run --release
```
Default listen address: `ws://127.0.0.1:8080/ws`

## Docker Deployment
```bash
docker build -t argon-listen-relay .
docker run -d -p 8080:8080 --name argon-relay --restart unless-stopped argon-listen-relay
```

## Cloud Hosting Options
- **Fly.io**: Run `fly launch` and `fly deploy`.
- **Railway / Render**: Deploy as a Web Service on port 8080.
- **VPS with Caddy**:
  ```caddyfile
  relay.yourdomain.com {
      reverse_proxy 127.0.0.1:8080
  }
  ```
