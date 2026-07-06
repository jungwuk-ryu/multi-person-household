#!/usr/bin/env bash
# Cloudflare QUICK tunnel: exposes the local backend at a random https://<random>.trycloudflare.com URL.
# No Cloudflare account or domain required.
#
# IMPORTANT: the URL is NEW every time you run this. After it prints, copy the
# https://<random>.trycloudflare.com URL into Vercel env  VITE_API_BASE_URL  and redeploy the frontend.
#
# Tip: run this inside tmux/screen so it survives your SSH session:
#   tmux new -s tunnel   ->   ./deploy/quick-tunnel.sh   ->   detach with Ctrl-b d
set -euo pipefail
PORT="${1:-8000}"
echo "Starting Cloudflare quick tunnel -> http://127.0.0.1:${PORT}"
echo "Look for the https://<random>.trycloudflare.com line below."
exec cloudflared tunnel --url "http://127.0.0.1:${PORT}"
