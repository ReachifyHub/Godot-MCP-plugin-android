import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const HOST = "0.0.0.0";
const PORT = Number(process.env.PORT || 3000);
const PUBLIC_DIR = path.join(__dirname, "public");
const ADDON_DIR = path.join(__dirname, "addons", "godot_mcp_android");
const DOCS_DIR = path.join(__dirname, "docs");

const ALLOWED_DOCS = {
  readme: path.join(__dirname, "README.md"),
  installation: path.join(DOCS_DIR, "INSTALLATION.md"),
  android: path.join(DOCS_DIR, "ANDROID_COMPATIBILITY.md"),
  tests: path.join(DOCS_DIR, "TEST_RESULTS.md"),
  unported: path.join(DOCS_DIR, "UNPORTED_TOOLS.md"),
  tools: path.join(DOCS_DIR, "TOOLS.md"),
};

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".txt": "text/plain; charset=utf-8",
};

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(body),
    "Cache-Control": "no-store",
  });
  res.end(body);
}

function readPluginCfg() {
  const cfgPath = path.join(ADDON_DIR, "plugin.cfg");
  const info = {
    name: "Godot MCP Android",
    description: "",
    author: "",
    version: "unknown",
  };
  if (!fs.existsSync(cfgPath)) return info;
  const text = fs.readFileSync(cfgPath, "utf8");
  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    const match = line.match(/^([a-z_]+)\s*=\s*"([^"]*)"$/);
    if (match) {
      info[match[1]] = match[2];
    }
  }
  return info;
}

function listAddonFiles(dir, prefix = "") {
  if (!fs.existsSync(dir)) return [];
  const entries = fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
  const files = [];
  for (const entry of entries) {
    const rel = prefix ? `${prefix}/${entry.name}` : entry.name;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      files.push(...listAddonFiles(full, rel));
    } else if (entry.name.endsWith(".gd") || entry.name === "plugin.cfg") {
      const stat = fs.statSync(full);
      files.push({ path: `addons/godot_mcp_android/${rel}`, size: stat.size });
    }
  }
  return files;
}

function parseToolsCatalog() {
  const toolsPath = ALLOWED_DOCS.tools;
  if (!fs.existsSync(toolsPath)) return { categories: [], tools: [] };
  const text = fs.readFileSync(toolsPath, "utf8");
  const lines = text.split(/\r?\n/);
  const categories = [];
  const tools = [];
  let currentCategory = "";

  for (const line of lines) {
    const catMatch = line.match(/^##\s+Category:\s+`([^`]+)`\s+\((\d+)\)/);
    if (catMatch) {
      currentCategory = catMatch[1];
      categories.push({ name: currentCategory, count: Number(catMatch[2]) });
      continue;
    }
    if (!currentCategory || !line.startsWith("| `")) continue;
    const cols = line
      .split("|")
      .slice(1, -1)
      .map((c) => c.trim());
    if (cols.length < 6) continue;
    tools.push({
      category: currentCategory,
      name: cols[0].replaceAll("`", ""),
      origin: cols[1],
      mode: cols[2],
      requiredArgs: cols[3].replaceAll("`", ""),
      safety: cols[4].replaceAll("`", ""),
      description: cols[5],
    });
  }

  return { categories, tools };
}

function serveStatic(reqPath, res) {
  const rel = reqPath === "/" ? "index.html" : reqPath.replace(/^\/+/, "");
  if (rel === "icon.svg") {
    const iconPath = path.join(__dirname, "icon.svg");
    if (fs.existsSync(iconPath)) {
      const data = fs.readFileSync(iconPath);
      res.writeHead(200, { "Content-Type": "image/svg+xml", "Content-Length": data.length });
      res.end(data);
      return true;
    }
  }
  const safePath = path.normalize(path.join(PUBLIC_DIR, rel));
  if (!safePath.startsWith(PUBLIC_DIR + path.sep) && safePath !== PUBLIC_DIR) {
    return false;
  }
  if (!fs.existsSync(safePath) || !fs.statSync(safePath).isFile()) {
    return false;
  }
  const ext = path.extname(safePath).toLowerCase();
  const data = fs.readFileSync(safePath);
  res.writeHead(200, {
    "Content-Type": MIME_TYPES[ext] || "application/octet-stream",
    "Content-Length": data.length,
    "Cache-Control": "no-store",
  });
  res.end(data);
  return true;
}

const server = http.createServer((req, res) => {
  const reqUrl = new URL(req.url || "/", `http://${req.headers.host || "localhost"}`);
  const pathname = reqUrl.pathname;

  if (req.method === "GET" && pathname === "/health") {
    return sendJson(res, 200, { ok: true, service: "godot-mcp-android-companion", port: PORT });
  }

  if (req.method === "GET" && pathname === "/api/info") {
    const plugin = readPluginCfg();
    const files = listAddonFiles(ADDON_DIR);
    const catalog = parseToolsCatalog();
    return sendJson(res, 200, {
      plugin,
      transports: {
        http: "http://127.0.0.1:8765",
        httpRpc: "http://127.0.0.1:8765/rpc",
        health: "http://127.0.0.1:8765/health",
        websocket: "ws://127.0.0.1:8766",
      },
      stats: {
        totalTools: catalog.tools.length,
        originalTools: catalog.tools.filter((t) => t.origin.toLowerCase().includes("original")).length,
        portedTools: catalog.tools.filter((t) => !t.origin.toLowerCase().includes("original")).length,
        categories: catalog.categories.length,
        gdFiles: files.filter((f) => f.path.endsWith(".gd")).length,
      },
      categories: catalog.categories,
      tools: catalog.tools,
      files,
    });
  }

  if (req.method === "GET" && pathname.startsWith("/api/docs/")) {
    const key = pathname.slice("/api/docs/".length).toLowerCase();
    const filePath = ALLOWED_DOCS[key];
    if (!filePath || !fs.existsSync(filePath)) {
      return sendJson(res, 404, { ok: false, error: "Document not found" });
    }
    const content = fs.readFileSync(filePath, "utf8");
    return sendJson(res, 200, { ok: true, name: path.basename(filePath), content });
  }

  if (req.method === "GET" && serveStatic(pathname, res)) {
    return;
  }

  sendJson(res, 404, { ok: false, error: "Not found" });
});

server.listen(PORT, HOST, () => {
  console.log(`Godot MCP Android companion server listening on http://${HOST}:${PORT}`);
});
