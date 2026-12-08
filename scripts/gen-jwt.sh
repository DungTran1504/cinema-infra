#!/usr/bin/env bash
# Sinh cặp khóa RSA 2048 cho JWT của cụm GCP (khác khóa dev trong cinema-be/config/dev-jwt).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DIR="$ROOT/secrets/gcp-jwt"
[ -f "$DIR/private.pem" ] && { echo "đã có $DIR/private.pem — giữ nguyên"; exit 0; }
umask 077; mkdir -p "$DIR"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$DIR/private.pem" 2>/dev/null
openssl pkey -in "$DIR/private.pem" -pubout -out "$DIR/public.pem"
echo "đã sinh $DIR/{private,public}.pem"
