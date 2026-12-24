"use strict";

const fs = require("node:fs");
const http = require("node:http");

const configPath = process.env.CCR_GATEWAY_CONFIG;
if (!configPath) throw new Error("CCR_GATEWAY_CONFIG is required");
const config = JSON.parse(fs.readFileSync(configPath, "utf8"));
const allowedClients = new Set(config.allowed_client_ips || []);
const bindIp = config.bind_ip;
const port = Number(config.port || 3458);
const upstreamHost = config.upstream_host || "127.0.0.1";
const upstreamPort = Number(config.upstream_port || 3456);

if (!bindIp) {
  throw new Error("Gateway config needs bind_ip");
}

const allowedRoutes = new Set([
  "GET /v1/models",
  "POST /v1/messages",
  "POST /v1/messages/count_tokens",
]);
const hopByHopHeaders = new Set([
  "connection",
  "keep-alive",
  "proxy-authenticate",
  "proxy-authorization",
  "te",
  "trailer",
  "transfer-encoding",
  "upgrade",
]);

function json(res, statusCode, value) {
  const body = Buffer.from(JSON.stringify(value));
  res.writeHead(statusCode, {
    "content-type": "application/json; charset=utf-8",
    "content-length": body.length,
    "cache-control": "no-store",
  });
  res.end(body);
}

const server = http.createServer((req, res) => {
  const peer = (req.socket.remoteAddress || "").replace(/^::ffff:/, "");
  if (!allowedClients.has(peer)) {
    json(res, 403, { error: "client address is not allowed" });
    return;
  }

  let pathname;
  try {
    pathname = new URL(req.url, "http://ccr-gateway.invalid").pathname;
  } catch {
    json(res, 400, { error: "invalid request path" });
    return;
  }

  if (req.method === "GET" && pathname === "/healthz") {
    json(res, 200, { status: "ok" });
    return;
  }
  if (!allowedRoutes.has(`${req.method} ${pathname}`)) {
    json(res, 404, { error: "route not available" });
    return;
  }

  const headers = {};
  for (const [name, value] of Object.entries(req.headers)) {
    if (!hopByHopHeaders.has(name.toLowerCase()) && name.toLowerCase() !== "host") {
      headers[name] = value;
    }
  }

  const upstream = http.request(
    {
      host: upstreamHost,
      port: upstreamPort,
      method: req.method,
      path: req.url,
      headers,
      timeout: 900000,
    },
    (upstreamRes) => {
      const responseHeaders = {};
      for (const [name, value] of Object.entries(upstreamRes.headers)) {
        if (value !== undefined && !hopByHopHeaders.has(name.toLowerCase())) {
          responseHeaders[name] = value;
        }
      }
      res.writeHead(upstreamRes.statusCode || 502, responseHeaders);
      upstreamRes.pipe(res);
    },
  );

  upstream.on("timeout", () => upstream.destroy(new Error("CCR upstream timeout")));
  upstream.on("error", () => {
    if (!res.headersSent) json(res, 502, { error: "CCR upstream unavailable" });
    else res.destroy();
  });
  req.on("aborted", () => upstream.destroy());
  res.on("close", () => {
    if (!res.writableEnded) upstream.destroy();
  });
  req.pipe(upstream);
});

server.requestTimeout = 0;
server.timeout = 0;
server.listen(port, bindIp, () => {
  console.log(`CCR inference gateway listening on ${bindIp}:${port}`);
});

server.on("error", (error) => {
  console.error(`CCR inference gateway failed: ${error.message}`);
  process.exitCode = 1;
});

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, () => server.close(() => process.exit(0)));
}
