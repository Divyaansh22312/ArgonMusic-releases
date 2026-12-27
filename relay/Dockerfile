# Multi-stage Dockerfile for ArgonMusic Listen Together Relay
# Builder stage
FROM rust:1.80-alpine AS builder

RUN apk add --no-cache musl-dev

WORKDIR /app
COPY Cargo.toml Cargo.lock* ./
# Pre-build dummy to cache dependencies
RUN mkdir src && echo "fn main() {}" > src/main.rs && cargo build --release && rm -rf src

# Copy real source
COPY src ./src
RUN touch src/main.rs && cargo build --release

# Runtime stage (minimal distroless / alpine)
FROM alpine:3.20

RUN apk add --no-cache ca-certificates

WORKDIR /app
COPY --from=builder /app/target/release/argon-listen-relay /app/argon-listen-relay

ENV PORT=8080
EXPOSE 8080

USER nobody:nobody

ENTRYPOINT ["/app/argon-listen-relay"]
