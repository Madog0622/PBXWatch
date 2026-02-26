# FreePBX Monitor (iOS)

Cloud-hosted, multi-user FreePBX monitoring platform with a native iOS app.

## Structure
- `services/api` Node.js + TypeScript API (multi-user, DB, encrypted PBX creds)
- `apps/ios/PBXWatch` SwiftUI iOS app (iOS 17+, Xcode project via XcodeGen)

## Local dev (API)
1. Configure env:
   ```bash
   cp services/api/.env.example services/api/.env
   ```
2. Set `DATABASE_URL`, `JWT_SECRET`, and `ENCRYPTION_KEY`.
3. Install dependencies:
   ```bash
   npm install
   ```
4. Generate Prisma client:
   ```bash
   npm --workspace services/api run prisma:generate
   ```
5. Run DB migrations:
   ```bash
   npm --workspace services/api run prisma:migrate
   ```
6. Start API:
   ```bash
   npm run dev:api
   ```

## iOS app (Xcode)
This repo uses XcodeGen to generate the `.xcodeproj`.

1. Install XcodeGen:
   ```bash
   brew install xcodegen
   ```
2. Generate the project:
   ```bash
   cd apps/ios/PBXWatch
   xcodegen
   ```
3. Open `apps/ios/PBXWatch/PBXWatch.xcodeproj` in Xcode.
4. The app is preconfigured to use the hosted API at `https://api.pbxwatch.com`.

## PBX agent (FreePBX 17)
The PBX agent runs on your PBX and sends status to the API. The installer script lives in `agent/install.sh` (host it on GitHub and/or proxy it via your API).

Install command (example):
```bash
curl -sSL https://api.pbxwatch.com/agent/install | sudo bash
```

The installer prompts for a pairing code generated in the app.

Agent capabilities:
- Asterisk CLI (status, calls, registrations, queues)
- AMI ping (connectivity/latency)
- Optional FreePBX REST endpoints (user-provided paths)
- Optional DB CDR read (MySQL/MariaDB)

## Production deployment (VPS)
1. Provision a VPS (Ubuntu 22.04 recommended)
2. Install Node.js 20 and Postgres 15
3. Create a database and user
4. Set env vars (example below)
5. Run migrations, then run the API with `systemd` or `pm2`

Minimum env:
```
HOST=0.0.0.0
PORT=4000
DATABASE_URL=postgresql://user:password@host:5432/freepbx_monitor
JWT_SECRET=your-strong-secret
ENCRYPTION_KEY=base64-32bytes
```

## Docker (optional)
```bash
docker compose up --build
```
Then update the API env in `docker-compose.yml`.

## Product focus
This app is a monitoring companion. It avoids any destructive controls and keeps interactions safe.

## Product focus
PBX Watch is a monitoring companion. It prioritizes visibility, call activity, alerts, and safe toggles only.

## Security notes
- PBX credentials are stored encrypted (AES-256-GCM)
- API requires auth for all PBX access
- Each user only sees their own PBX connections
