# 다인가구 배포 런북 (Oracle A1 + Cloudflare Quick Tunnel + Vercel)

Chosen setup: existing A1 instance (SSH to be configured) · free quick tunnel · MOCK_AI first.

```
[browser] --https--> [Vercel frontend] --fetch(VITE_API_BASE_URL)-->
   https://<random>.trycloudflare.com  --(Cloudflare)--> cloudflared --> 127.0.0.1:8000 (uvicorn FastAPI + SQLite)
```

---

## Phase 0 — SSH into the Oracle instance

You need: the instance **public IP** and the **SSH private key** from when it was created.

```bash
chmod 600 /path/to/your-key.key
ssh -i /path/to/your-key.key ubuntu@<PUBLIC_IP>      # Ubuntu image => user "ubuntu"; Oracle Linux => "opc"
```

If it hangs/refuses:
- OCI Console → your instance's VCN → **Security List** → add Ingress rule: TCP **22** from `0.0.0.0/0` (or your IP).
- Ubuntu OCI images allow 22 by default; if you changed iptables, re-allow 22.

If you **lost the private key**: since the box is empty (fresh deploy), fastest is to **terminate & recreate** the A1 instance with a new key, or add a new key by attaching the boot volume to another instance. (Ask and I'll walk you through whichever.)

---

## Phase 1 — Prepare the instance

```bash
sudo apt update && sudo apt install -y git python3-venv
# uv (installs to ~/.local/bin)
curl -LsSf https://astral.sh/uv/install.sh | sh
source ~/.bashrc   # or: export PATH="$HOME/.local/bin:$PATH"

# cloudflared (ARM64)
curl -L -o cloudflared.deb https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64.deb
sudo dpkg -i cloudflared.deb
cloudflared --version
```

---

## Phase 2 — Backend

```bash
cd ~
git clone https://github.com/jungwuk-ryu/multi-person-household.git
cd multi-person-household/backend
uv sync                                   # installs from uv.lock (openai 2.36.0 — matches the code)

# env
cp ../deploy/backend.env.example .env     # then edit CLIENT_ORIGIN after the Vercel deploy
# quick check (Ctrl-C to stop):
uv run uvicorn app.main:app --host 127.0.0.1 --port 8000
# in another shell:  curl http://127.0.0.1:8000/health   ->  {"status":"ok"}
```

Run it as a service so it stays up / restarts:

```bash
sudo cp ~/multi-person-household/deploy/daingagu-backend.service /etc/systemd/system/
# (edit the file first if your user/path differ from ubuntu:/home/ubuntu)
sudo systemctl daemon-reload
sudo systemctl enable --now daingagu-backend
systemctl status daingagu-backend --no-pager
curl http://127.0.0.1:8000/health
```

---

## Phase 3 — Quick tunnel

```bash
cd ~/multi-person-household
tmux new -s tunnel          # keep it alive after logout
./deploy/quick-tunnel.sh    # prints  https://<random>.trycloudflare.com
# detach: Ctrl-b then d
```

Verify from anywhere:

```bash
curl https://<random>.trycloudflare.com/health   ->  {"status":"ok"}
```

Copy that URL — it goes into Vercel next. (It changes every time the tunnel restarts.)

---

## Phase 4 — Vercel (frontend)

- Import the GitHub repo (or `vercel` CLI from the repo root).
- Framework: **Vite** · Build: `npm run build` · Output: `dist` · Root: repo root.
- Env var: `VITE_API_BASE_URL = https://<random>.trycloudflare.com`  (must be https)
- Deploy → note the Vercel domain (e.g. `your-app.vercel.app`).

---

## Phase 5 — Wire CORS + verify

```bash
# on Oracle: set the real Vercel origin so the browser is allowed
cd ~/multi-person-household/backend
sed -i 's#^CLIENT_ORIGIN=.*#CLIENT_ORIGIN=https://your-app.vercel.app#' .env
sudo systemctl restart daingagu-backend
```

Open the Vercel URL in a browser → feed loads, upload works, AI flows return mock results.

### Notes / gotchas
- Quick-tunnel URL changes on every restart → update `VITE_API_BASE_URL` in Vercel and redeploy each time.
- Backend CORS reads a single `CLIENT_ORIGIN`. To also allow Vercel **preview** URLs, `backend/app/main.py` needs a small patch (comma-separated origins). Ask when you want it.
- Cloudflare free proxy caps a single request at ~100s. Fine with MOCK_AI; matters only for slow real image generation.
