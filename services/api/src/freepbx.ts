import { Client } from "ssh2";

export type FreepbxStatus = {
  freepbxVersion: string;
  asteriskVersion: string;
  uptimeSeconds: number;
  activeCalls: number;
  registeredEndpoints: number;
  alarms: string[];
};

export type Session = {
  id: string;
  user: string;
  ip: string;
  lastActive: string;
};

export type Trunk = {
  id: string;
  name: string;
  status: string;
  latencyMs: number | null;
};

export type Sip = {
  endpoint: string;
  status: string;
  ip: string | null;
  lastSeen: string | null;
};

export type Call = {
  id: string;
  from: string;
  to: string;
  state: string;
  startedAt: string;
};

export type Extension = {
  id: string;
  extension: string;
  status: string;
  ip: string | null;
  lastSeen: string | null;
  forwardingEnabled: boolean;
};

export type Recording = {
  id: string;
  name: string;
  path: string;
  createdAt: string | null;
};

export type Alert = {
  id: string;
  severity: "info" | "warning" | "critical";
  message: string;
  createdAt: string;
};

export type SshConfig = {
  host: string;
  port: number;
  username: string;
  password?: string;
  privateKey?: string;
};

function execSsh(config: SshConfig, command: string): Promise<string> {
  return new Promise((resolve, reject) => {
    const conn = new Client();
    conn
      .on("ready", () => {
        conn.exec(command, (err, stream) => {
          if (err) {
            conn.end();
            reject(err);
            return;
          }
          let out = "";
          let errOut = "";
          stream
            .on("close", () => {
              conn.end();
              if (errOut.trim()) {
                reject(new Error(errOut));
              } else {
                resolve(out);
              }
            })
            .on("data", (data: Buffer) => {
              out += data.toString();
            });
          stream.stderr.on("data", (data: Buffer) => {
            errOut += data.toString();
          });
        });
      })
      .on("error", (e) => reject(e))
      .connect(config);
  });
}

function parseUptimeSeconds(output: string): number {
  const line = output
    .split("\n")
    .find((l) => l.toLowerCase().includes("uptime"));
  if (!line) return 0;

  const dayMatch = line.match(/(\d+)\s+day/);
  const timeMatch = line.match(/(\d+):(\d+):(\d+)/);

  const days = dayMatch ? Number(dayMatch[1]) : 0;
  if (!timeMatch) return days * 86400;
  const hours = Number(timeMatch[1]);
  const mins = Number(timeMatch[2]);
  const secs = Number(timeMatch[3]);

  return days * 86400 + hours * 3600 + mins * 60 + secs;
}

function parseActiveCalls(output: string): number {
  const match = output.match(/(\d+)\s+active calls?/i);
  return match ? Number(match[1]) : 0;
}

function parseRegisteredEndpoints(output: string): number {
  const match = output.match(/Endpoints:\s*(\d+)/i);
  if (match) return Number(match[1]);

  const lines = output
    .split("\n")
    .filter((l) => l.trim() && !l.toLowerCase().includes("endpoint"));
  return Math.max(0, lines.length - 1);
}

function parseTrunks(output: string): Trunk[] {
  const lines = output
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l && !l.toLowerCase().startsWith("registration"));

  return lines.map((line, idx) => ({
    id: `trunk_${idx}`,
    name: line.split(/\s+/)[0] || `trunk_${idx}`,
    status: line.toLowerCase().includes("registered") ? "OK" : "Unknown",
    latencyMs: null
  }));
}

function parseSips(output: string): Sip[] {
  const lines = output
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l && !l.toLowerCase().includes("endpoint"));

  return lines.map((line) => {
    const parts = line.split(/\s+/);
    const endpoint = parts[0] || "unknown";
    const status = parts.slice(1, 4).join(" ") || "Unknown";
    return {
      endpoint,
      status,
      ip: null,
      lastSeen: null
    };
  });
}

export async function getFreepbxStatus(config: SshConfig): Promise<FreepbxStatus> {
  const [uptimeOut, callsOut, endpointsOut] = await Promise.all([
    execSsh(config, "asterisk -rx \"core show uptime\""),
    execSsh(config, "asterisk -rx \"core show channels count\""),
    execSsh(config, "asterisk -rx \"pjsip show endpoints\" | head -n 5")
  ]);

  return {
    freepbxVersion: "17",
    asteriskVersion: "unknown",
    uptimeSeconds: parseUptimeSeconds(uptimeOut),
    activeCalls: parseActiveCalls(callsOut),
    registeredEndpoints: parseRegisteredEndpoints(endpointsOut),
    alarms: []
  };
}

export async function getSessions(_config: SshConfig): Promise<Session[]> {
  return [];
}

export async function getTrunks(config: SshConfig): Promise<Trunk[]> {
  const out = await execSsh(config, "asterisk -rx \"pjsip show registrations\" | head -n 20");
  return parseTrunks(out);
}

export async function getSips(config: SshConfig): Promise<Sip[]> {
  const out = await execSsh(config, "asterisk -rx \"pjsip show endpoints\" | head -n 50");
  return parseSips(out);
}

export async function getCalls(config: SshConfig): Promise<Call[]> {
  const out = await execSsh(config, "asterisk -rx \"core show channels concise\" | head -n 20");
  const lines = out
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean);

  return lines.map((line, idx) => {
    const parts = line.split("!");
    return {
      id: `call_${idx}`,
      from: parts[2] || "unknown",
      to: parts[3] || "unknown",
      state: parts[4] || "unknown",
      startedAt: new Date().toISOString()
    };
  });
}

export async function getExtensions(config: SshConfig): Promise<Extension[]> {
  const sips = await getSips(config);
  return sips.map((sip, idx) => ({
    id: `ext_${idx}`,
    extension: sip.endpoint,
    status: sip.status,
    ip: sip.ip,
    lastSeen: sip.lastSeen,
    forwardingEnabled: false
  }));
}

export async function getRecordings(config: SshConfig): Promise<Recording[]> {
  const out = await execSsh(
    config,
    "ls -t /var/spool/asterisk/monitor 2>/dev/null | head -n 20"
  );
  const files = out
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean);

  return files.map((file, idx) => ({
    id: `rec_${idx}`,
    name: file,
    path: `/var/spool/asterisk/monitor/${file}`,
    createdAt: null
  }));
}

export function buildAlerts(status: FreepbxStatus): Alert[] {
  const now = new Date().toISOString();
  const alerts: Alert[] = [];

  if (status.registeredEndpoints === 0) {
    alerts.push({
      id: "endpoints_down",
      severity: "critical",
      message: "No endpoints registered",
      createdAt: now
    });
  }

  if (status.activeCalls > 50) {
    alerts.push({
      id: "high_call_volume",
      severity: "warning",
      message: "High call volume detected",
      createdAt: now
    });
  }

  return alerts;
}

export async function setCallForwarding(
  _config: SshConfig,
  _extension: string,
  _enabled: boolean
): Promise<void> {
  throw new Error("Forwarding not configured");
}
