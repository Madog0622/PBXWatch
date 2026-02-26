import { config as loadEnv } from "dotenv";
import { dirname, resolve } from "path";
import { fileURLToPath } from "url";
import cors from "cors";
import express from "express";
import rateLimit from "express-rate-limit";
import helmet from "helmet";
import { createHash, randomBytes } from "crypto";
import { readFile } from "fs/promises";
import {
  parseLogin,
  parseRegister,
  issueToken,
  authenticateUser,
  registerUser,
  verifyToken
} from "./auth";
import {
  getFreepbxStatus,
  getSessions,
  getTrunks,
  getSips,
  getCalls,
  getExtensions,
  getRecordings,
  buildAlerts,
  setCallForwarding,
  SshConfig
} from "./freepbx";
import { prisma } from "./db";
import { decryptSecret, encryptSecret } from "./crypto";

const __dirname = dirname(fileURLToPath(import.meta.url));
loadEnv({ path: resolve(__dirname, "../.env") });

const app = express();
app.set("trust proxy", 1);

app.use(
  cors({
    origin: (origin, callback) => {
      const allowed = (process.env.CORS_ORIGINS || "")
        .split(",")
        .map((s) => s.trim())
        .filter(Boolean);
      if (!origin || allowed.length === 0 || allowed.includes(origin)) {
        return callback(null, true);
      }
      return callback(new Error("Not allowed by CORS"));
    }
  })
);

app.use(
  helmet({
    contentSecurityPolicy: false
  })
);

app.use(express.json({ limit: "200kb" }));

app.use((req, res, next) => {
  if (process.env.NODE_ENV === "production") {
    const proto = req.headers["x-forwarded-proto"];
    if (proto && proto !== "https") {
      return res.status(400).json({ error: "HTTPS required" });
    }
  }
  next();
});

const port = Number(process.env.PORT || 4000);
const host = process.env.HOST || "0.0.0.0";
const pairingTtlMinutes = Number(process.env.PAIRING_TTL_MINUTES || 10);
const agentHeartbeatSeconds = Number(process.env.AGENT_HEARTBEAT_SECONDS || 120);

function hashToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

function generatePairingCode(): string {
  const value = randomBytes(4).readUInt32BE(0) % 1000000;
  return String(value).padStart(6, "0");
}

function isAgentConnected(lastSeen?: Date | null): boolean {
  if (!lastSeen) return false;
  const ageSeconds = (Date.now() - lastSeen.getTime()) / 1000;
  return ageSeconds <= agentHeartbeatSeconds;
}

app.get("/health", (_req, res) => {
  res.json({ ok: true, service: "freepbx-monitor-api" });
});

app.get("/agent/install", async (_req, res) => {
  try {
    const scriptPath = resolve(__dirname, "../../../agent/install.sh");
    const script = await readFile(scriptPath, "utf8");
    res.type("text/plain").send(script);
  } catch (err) {
    res.status(404).type("text/plain").send("Installer not found");
  }
});

app.get("/agent/agent.py", async (_req, res) => {
  try {
    const scriptPath = resolve(__dirname, "../../../agent/agent.py");
    const script = await readFile(scriptPath, "utf8");
    res.type("text/plain").send(script);
  } catch (err) {
    res.status(404).type("text/plain").send("Agent not found");
  }
});

const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 20,
  standardHeaders: true,
  legacyHeaders: false
});

app.post("/auth/register", authLimiter, async (req, res) => {
  try {
    const { email, password } = parseRegister(req.body);
    const user = await registerUser(email, password);
    const token = issueToken(user.id, user.email);
    res.json({ token });
  } catch (err) {
    res.status(400).json({ error: "Registration failed" });
  }
});

app.post("/auth/login", authLimiter, async (req, res) => {
  try {
    const { email, password } = parseLogin(req.body);
    const user = await authenticateUser(email, password);
    if (!user) return res.status(401).json({ error: "Invalid credentials" });
    const token = issueToken(user.id, user.email);
    return res.json({ token });
  } catch (err) {
    return res.status(400).json({ error: "Invalid request" });
  }
});

app.get("/auth/me", (req, res) => {
  const auth = req.headers.authorization || "";
  const token = auth.replace("Bearer ", "");
  try {
    const payload = verifyToken(token);
    res.json({ ok: true, payload });
  } catch (err) {
    res.status(401).json({ error: "Unauthorized" });
  }
});

app.use((req, res, next) => {
  if (req.path.startsWith("/auth")) return next();
  if (req.path.startsWith("/agent")) return next();
  const auth = req.headers.authorization || "";
  const token = auth.replace("Bearer ", "");
  if (!token) return res.status(401).json({ error: "Unauthorized" });
  try {
    const payload = verifyToken(token);
    (req as any).auth = payload;
    return next();
  } catch (err) {
    return res.status(401).json({ error: "Unauthorized" });
  }
});

async function getPbxConfig(userId: string, pbxId: string): Promise<SshConfig> {
  const record = await prisma.pbxConnection.findFirst({
    where: { id: pbxId, userId }
  });
  if (!record) throw new Error("PBX not found");
  return {
    host: record.host,
    port: record.port,
    username: record.username,
    password: decryptSecret(record.passwordEnc)
  };
}

async function getPbxSnapshot(userId: string, pbxId: string) {
  return prisma.pbxConnection.findFirst({
    where: { id: pbxId, userId },
    select: {
      id: true,
      agentLastSeen: true,
      agentVersion: true,
      agentName: true,
      statusJson: true,
      trunksJson: true,
      sipsJson: true,
      callsJson: true,
      extensionsJson: true,
      recordingsJson: true,
      alertsJson: true,
      queuesJson: true,
      extraJson: true
    }
  });
}

app.get("/pbx", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  const list = await prisma.pbxConnection.findMany({
    where: { userId },
    select: { id: true, name: true, host: true, port: true, username: true }
  });
  res.json(list);
});

app.post("/pbx", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  const { name, host, port, username, password } = req.body || {};
  if (!name || !host || !username || !password) {
    return res.status(400).json({ error: "Invalid PBX config" });
  }
  const record = await prisma.pbxConnection.create({
    data: {
      userId,
      name,
      host,
      port: Number(port || 22),
      username,
      passwordEnc: encryptSecret(String(password))
    }
  });
  res.json({ id: record.id });
});

app.post("/pbx/pair/start", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  const { pbxId } = req.body || {};
  if (!pbxId) return res.status(400).json({ error: "Missing pbxId" });

  const pbx = await prisma.pbxConnection.findFirst({
    where: { id: String(pbxId), userId }
  });
  if (!pbx) return res.status(404).json({ error: "PBX not found" });

  const pairingCode = generatePairingCode();
  const expiresAt = new Date(Date.now() + pairingTtlMinutes * 60 * 1000);

  await prisma.pbxConnection.update({
    where: { id: pbx.id },
    data: { pairingCode, pairingExpiresAt: expiresAt }
  });

  res.json({ pairingCode, expiresAt: expiresAt.toISOString() });
});

app.put("/pbx/:id", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  const pbxId = req.params.id;
  const { name, host, port, username, password } = req.body || {};

  const data: any = {};
  if (name) data.name = name;
  if (host) data.host = host;
  if (port) data.port = Number(port);
  if (username) data.username = username;
  if (password) data.passwordEnc = encryptSecret(String(password));

  await prisma.pbxConnection.updateMany({
    where: { id: pbxId, userId },
    data
  });
  res.json({ ok: true });
});

app.delete("/pbx/:id", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  const pbxId = req.params.id;
  await prisma.pbxConnection.deleteMany({ where: { id: pbxId, userId } });
  res.json({ ok: true });
});

app.post("/agent/pair", async (req, res) => {
  const { pairingCode, agentName, agentVersion } = req.body || {};
  if (!pairingCode) return res.status(400).json({ error: "Missing pairing code" });

  const now = new Date();
  const pbx = await prisma.pbxConnection.findFirst({
    where: {
      pairingCode: String(pairingCode),
      pairingExpiresAt: { gt: now }
    }
  });

  if (!pbx) return res.status(401).json({ error: "Invalid or expired pairing code" });

  const agentToken = randomBytes(32).toString("base64url");
  const tokenHash = hashToken(agentToken);

  await prisma.pbxConnection.update({
    where: { id: pbx.id },
    data: {
      pairingCode: null,
      pairingExpiresAt: null,
      agentTokenHash: tokenHash,
      agentLastSeen: now,
      pairedAt: now,
      agentName: agentName ? String(agentName) : pbx.agentName,
      agentVersion: agentVersion ? String(agentVersion) : pbx.agentVersion,
      agentIp: (req as any).ip || pbx.agentIp
    }
  });

  res.json({ agentToken, pbxId: pbx.id });
});

app.post("/agent/checkin", async (req, res) => {
  const auth = req.headers.authorization || "";
  let token = auth.startsWith("Bearer ") ? auth.replace("Bearer ", "") : "";
  if (!token && typeof req.headers["x-agent-token"] === "string") {
    token = req.headers["x-agent-token"] as string;
  }
  if (!token) return res.status(401).json({ error: "Unauthorized" });

  const tokenHash = hashToken(token);
  const pbx = await prisma.pbxConnection.findFirst({
    where: { agentTokenHash: tokenHash }
  });
  if (!pbx) return res.status(401).json({ error: "Unauthorized" });

  const payload = req.body || {};
  const now = new Date();

  await prisma.pbxConnection.update({
    where: { id: pbx.id },
    data: {
      agentLastSeen: now,
      agentName: payload.agentName ? String(payload.agentName) : pbx.agentName,
      agentVersion: payload.agentVersion ? String(payload.agentVersion) : pbx.agentVersion,
      agentIp: (req as any).ip || pbx.agentIp,
      statusJson: payload.status ?? pbx.statusJson,
      trunksJson: payload.trunks ?? pbx.trunksJson,
      sipsJson: payload.sips ?? pbx.sipsJson,
      callsJson: payload.calls ?? pbx.callsJson,
      extensionsJson: payload.extensions ?? pbx.extensionsJson,
      recordingsJson: payload.recordings ?? pbx.recordingsJson,
      alertsJson: payload.alerts ?? pbx.alertsJson,
      queuesJson: payload.queues ?? pbx.queuesJson,
      extraJson: payload.extra ?? pbx.extraJson
    }
  });

  res.json({ ok: true, pbxId: pbx.id });
});

app.get("/pbx/:id/status", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot && (snapshot.statusJson || snapshot.agentLastSeen)) {
      return res.json({
        id: snapshot.id,
        pbxId: snapshot.id,
        connected: isAgentConnected(snapshot.agentLastSeen),
        agentLastSeen: snapshot.agentLastSeen?.toISOString(),
        agentVersion: snapshot.agentVersion,
        statusJson: snapshot.statusJson ?? null
      });
    }

    const cfg = await getPbxConfig(userId, req.params.id);
    const status = await getFreepbxStatus(cfg);
    return res.json({
      id: req.params.id,
      pbxId: req.params.id,
      connected: false,
      statusJson: status
    });
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/sessions", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const cfg = await getPbxConfig(userId, req.params.id);
    res.json(await getSessions(cfg));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/trunks", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.trunksJson) return res.json(snapshot.trunksJson);
    const cfg = await getPbxConfig(userId, req.params.id);
    res.json(await getTrunks(cfg));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/sips", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.sipsJson) return res.json(snapshot.sipsJson);
    const cfg = await getPbxConfig(userId, req.params.id);
    res.json(await getSips(cfg));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/calls", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.callsJson) return res.json(snapshot.callsJson);
    const cfg = await getPbxConfig(userId, req.params.id);
    res.json(await getCalls(cfg));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/extensions", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.extensionsJson) return res.json(snapshot.extensionsJson);
    const cfg = await getPbxConfig(userId, req.params.id);
    res.json(await getExtensions(cfg));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.post("/pbx/:id/extensions/forwarding", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  const { extension, enabled } = req.body || {};
  if (!extension || typeof enabled !== "boolean") {
    return res.status(400).json({ error: "Invalid forwarding request" });
  }
  try {
    const cfg = await getPbxConfig(userId, req.params.id);
    await setCallForwarding(cfg, String(extension), Boolean(enabled));
    res.json({ ok: true });
  } catch (err) {
    res.status(501).json({ error: "Forwarding not configured" });
  }
});

app.get("/pbx/:id/recordings", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.recordingsJson) return res.json(snapshot.recordingsJson);
    const cfg = await getPbxConfig(userId, req.params.id);
    res.json(await getRecordings(cfg));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/alerts", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.alertsJson) return res.json(snapshot.alertsJson);
    const cfg = await getPbxConfig(userId, req.params.id);
    const status = await getFreepbxStatus(cfg);
    res.json(buildAlerts(status));
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/queues", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.queuesJson) return res.json(snapshot.queuesJson);
    res.json([]);
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.get("/pbx/:id/extra", async (req, res) => {
  const userId = (req as any).auth.sub as string;
  try {
    const snapshot = await getPbxSnapshot(userId, req.params.id);
    if (snapshot?.extraJson) return res.json(snapshot.extraJson);
    res.json({});
  } catch (err) {
    res.status(503).json({ error: "FreePBX not reachable" });
  }
});

app.listen(port, host, () => {
  console.log(`API listening on http://${host}:${port}`);
});
