// Speed test page + VM control + proxy in one file (uncensored GGUF, llama.cpp).
//
//   bun server.js                      # page on http://127.0.0.1:18400
//   SPEED_PORT=18500 bun server.js
//   MODEL_URL=http://127.0.0.1:18300 bun server.js
//   TIER=q4 GPU=G4 CTX=131072 bun server.js
//
// llama-server sends no CORS headers, so the browser cannot call it directly.
// This server serves index.html, forwards /api/chat to the tunneled API, and
// starts or stops the Colab VM with the scripts in the parent folder.

import { existsSync, mkdirSync } from "node:fs";
import { join, resolve } from "node:path";

// Do not read process.env.PORT: some dev runners set it to their own value.
const PORT = Number(process.env.SPEED_PORT || 18400);
// resolve() matters on Windows: a "dir/.." string does not work as a spawn cwd.
const ROOT = resolve(import.meta.dir, "..");
const LOGS = resolve(import.meta.dir, ".logs");
mkdirSync(LOGS, { recursive: true });

const HOME = process.env.HOME || process.env.USERPROFILE || "";
// Bash and ssh run the ProxyCommand through /bin/sh, which eats backslashes.
// A Windows path such as C:\Users\me\.local\bin\colab.exe must go out as
// C:/Users/me/.local/bin/colab.exe, or provisioning fails with "No such file".
const slashes = (p) => String(p).replaceAll("\\", "/");
const COLAB = (() => {
  if (process.env.COLAB_BIN) return slashes(process.env.COLAB_BIN);
  for (const c of [HOME + "/.local/bin/colab.exe", HOME + "/.local/bin/colab"]) {
    if (existsSync(c)) return slashes(c);
  }
  return "colab";
})();

const CFG = {
  tier: process.env.TIER || "q4",
  gpu: process.env.GPU || "G4",
  ctx: process.env.CTX || "131072",
  session: process.env.SESSION || "qwen4u",
  localPort: Number(process.env.LOCAL_PORT || 18300),
};
const UPSTREAM = (process.env.MODEL_URL || process.env.MAYA_URL || `http://127.0.0.1:${CFG.localPort}`).replace(/\/$/, "");
const LOGFILE = join(LOGS, "vm.log");
// Bash accepts forward slashes on every platform; backslashes in a redirect are risky.
const LOGFILE_SH = LOGFILE.replaceAll("\\", "/");

// One long-running job at a time: `start.sh` keeps the tunnel open, so the start
// job stays alive after the model is ready. Stop kills it.
let job = null; // { name: "start" | "stop", child, since }
let cached = { sessions: null, sessionsAt: 0, usage: null, usageAt: 0 };

const server = Bun.serve({
  hostname: "127.0.0.1",
  port: PORT,
  idleTimeout: 255,

  async fetch(req) {
    const url = new URL(req.url);

    if (url.pathname === "/" || url.pathname === "/index.html") {
      return new Response(Bun.file(import.meta.dir + "/index.html"), {
        headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" },
      });
    }

    if (url.pathname === "/api/vm" && req.method === "GET") {
      return json(await vmStatus());
    }

    if (url.pathname === "/api/vm/start" && req.method === "POST") {
      return json(await startVm());
    }

    if (url.pathname === "/api/vm/stop" && req.method === "POST") {
      return json(await stopVm());
    }

    if (url.pathname === "/api/models") {
      try {
        const r = await fetch(UPSTREAM + "/v1/models", { signal: AbortSignal.timeout(5000) });
        return new Response(await r.text(), {
          status: r.status,
          headers: { "content-type": "application/json" },
        });
      } catch (err) {
        return json({ error: "Cannot reach " + UPSTREAM + ": " + err.message }, 502);
      }
    }

    if (url.pathname === "/api/chat" && req.method === "POST") {
      const body = await req.text();
      const t0 = performance.now();
      let r;
      try {
        r = await fetch(UPSTREAM + "/v1/chat/completions", {
          method: "POST",
          headers: { "content-type": "application/json", accept: "text/event-stream" },
          body,
        });
      } catch (err) {
        return json({ error: "Cannot reach " + UPSTREAM + ": " + err.message }, 502);
      }
      console.log(
        `[chat] ${r.status} upstream headers in ${(performance.now() - t0).toFixed(0)} ms`,
      );
      return new Response(r.body, {
        status: r.status,
        headers: {
          "content-type": r.headers.get("content-type") || "text/event-stream",
          "cache-control": "no-store",
          "x-accel-buffering": "no",
        },
      });
    }

    return json({ error: "not found" }, 404);
  },
});

console.log(`speed test page: http://127.0.0.1:${server.port}`);
console.log(`upstream:        ${UPSTREAM}`);
console.log(`vm:              ${CFG.tier} on ${CFG.gpu}, ctx ${CFG.ctx}, session ${CFG.session}`);

// ---------- Colab state ----------

async function probeModel() {
  try {
    const r = await fetch(UPSTREAM + "/v1/models", { signal: AbortSignal.timeout(2500) });
    if (!r.ok) return null;
    const j = await r.json();
    return (j.data && j.data[0]) || null;
  } catch {
    return null;
  }
}

async function run(cmd, args, timeoutMs) {
  const p = Bun.spawn([cmd, ...args], {
    cwd: ROOT,
    stdout: "pipe",
    stderr: "pipe",
    env: shellEnv(),
  });
  const timer = setTimeout(() => p.kill(), timeoutMs);
  const [out, err] = await Promise.all([
    new Response(p.stdout).text(),
    new Response(p.stderr).text(),
  ]);
  clearTimeout(timer);
  const code = await p.exited;
  return { code, out: (out + err).trim() };
}

function shellEnv() {
  return { ...process.env, COLAB_BIN: COLAB, NO_COLOR: "1" };
}

// `colab sessions` takes a second, so cache it. The model probe is the truth.
async function sessions() {
  if (Date.now() - cached.sessionsAt < 10000) return cached.sessions;
  const r = await run(COLAB, ["sessions"], 20000);
  const found = [];
  for (const line of r.out.split(/\r?\n/)) {
    const m = line.match(/^\[([^\]]+)\]\s+(.+?)\s+\|\s+Hardware:\s*(.+?)\s+\|/);
    if (m) found.push({ session: m[1].trim(), id: m[2].trim(), hardware: m[3].trim() });
  }
  cached.sessions = found;
  cached.sessionsAt = Date.now();
  return found;
}

async function usage() {
  if (Date.now() - cached.usageAt < 30000) return cached.usage;
  const r = await run(COLAB, ["usage"], 20000);
  const bal = r.out.match(/Current balance:\s*([\d.]+)/);
  const rate = r.out.match(/Usage rate:\s*([\d.]+)/);
  cached.usage = {
    balance: bal ? Number(bal[1]) : null,
    rate: rate ? Number(rate[1]) : null,
  };
  cached.usageAt = Date.now();
  return cached.usage;
}

async function tailLog(max = 1800) {
  try {
    const text = await Bun.file(LOGFILE).text();
    return text.length > max ? "…" + text.slice(-max) : text;
  } catch {
    return "";
  }
}

async function vmStatus() {
  const model = await probeModel();
  const list = model ? [] : await sessions();
  const u = await usage();
  const named = list.find((s) => s.session === CFG.session) || null;
  // A CPU session is not the GPU VM. A stop leaves one behind, and the tunnel
  // loop makes a new one when it reconnects. Do not report that as "running".
  const onGpu = named && !/^cpu$/i.test((named.hardware || "").trim()) ? named : null;
  // A loaded model means the VM is up: skip the slow `colab sessions` call then.
  const mine = onGpu || (model ? { session: CFG.session, hardware: null } : null);
  return {
    model: model ? { id: model.id, ctx: model.context_length } : null,
    vm: mine ? { session: mine.session, hardware: mine.hardware } : null,
    leftover: !mine && named ? named.session : null,
    balance: u.balance,
    rate: u.rate,
    starting: !!job && job.name === "start",
    stopping: !!job && job.name === "stop",
    log: job ? await tailLog() : null,
    config: CFG,
  };
}

// ---------- VM start / stop ----------

function safeWord(v, fallback) {
  return /^[A-Za-z0-9_.-]+$/.test(String(v)) ? String(v) : fallback;
}

async function startVm() {
  if (job) return { ok: false, error: "A job is already running (" + job.name + ")." };
  if (await probeModel()) return { ok: true, note: "The model already answers." };

  const tier = safeWord(CFG.tier, "q4");
  const gpu = safeWord(CFG.gpu, "G4");
  const ctx = safeWord(CFG.ctx, "131072");
  const cmd =
    `exec ./start.sh ${tier} --gpu ${gpu} --ctx ${ctx} ` +
    `--port ${CFG.localPort} --session ${safeWord(CFG.session, "qwen4u")} >> ${quote(LOGFILE_SH)} 2>&1`;

  await Bun.write(LOGFILE, "");
  const child = Bun.spawn(["bash", "-c", cmd], {
    cwd: ROOT,
    stdout: "ignore",
    stderr: "ignore",
    env: shellEnv(),
  });
  job = { name: "start", child, since: Date.now() };
  const me = job;
  child.exited.then(() => {
    if (job === me) job = null;
  });
  cached.sessionsAt = 0;
  cached.usageAt = 0;
  console.log("[vm] start requested");
  return { ok: true, note: "Starting. The first start can take 20-40 minutes." };
}

async function stopVm() {
  if (job) {
    try {
      job.child.kill();
    } catch {}
    job = null;
  }
  const me = { name: "stop", since: Date.now() };
  job = me;
  await Bun.write(LOGFILE, "[stop] stopping the VM and the tunnel…\n");

  const r = await run(
    "bash",
    ["./stop.sh", "--session", safeWord(CFG.session, "qwen4u"), "--port", String(CFG.localPort)],
    120000,
  );
  await Bun.write(LOGFILE, r.out + "\n");
  if (job === me) job = null;
  cached.sessionsAt = 0;
  cached.usageAt = 0;
  console.log("[vm] stop done, exit " + r.code);
  return { ok: r.code === 0, log: r.out.slice(-2000) };
}

function quote(p) {
  return "'" + String(p).replace(/'/g, "'\\''") + "'";
}

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}
