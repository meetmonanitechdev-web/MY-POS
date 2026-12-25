# LiveRestro Backend API

## 1. Run Locally (USB or Same Wi-Fi)
```powershell
python backend\import_sql.py   # Optional: re-import from liverestro.sql
python backend\server.py       # Starts REST + SSE API on port 8080
```

## 2. Access From Any Wi-Fi or 4G/5G Mobile Data

### Option A: Quick HTTPS Tunnel from Your PC (Cloudflare Tunnel)
1. Install Cloudflare Tunnel once:
   ```powershell
   winget install Cloudflare.cloudflared
   ```
2. Expose port `8080` publicly over HTTPS:
   ```powershell
   cloudflared tunnel --url http://127.0.0.1:8080
   ```
3. Copy the generated `https://<random>.trycloudflare.com` URL and either:
   - Paste it in the app under **Admin / Drawer → Settings → Backend API Base URL**, or
   - Build an APK pointing directly to it:
     ```powershell
     flutter build apk --release --dart-define=API_URL=https://<random>.trycloudflare.com
     ```

### Option B: Always-On 24/7 Cloud Hosting
`backend/server.py` and `backend/liverestro.db` use only the Python 3 standard library (`http.server`, `sqlite3`) with zero external packages. Deploy the `backend/` folder to any Linux VPS, Render, Railway, or Fly.io instance with:
```bash
python3 server.py
```
Then set `https://your-domain.com` in **Settings** or pass `--dart-define=API_URL=https://your-domain.com` when building the Android APK.
