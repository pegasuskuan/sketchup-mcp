/**
 * MCP TCP ↔ stdio 持久橋接器
 * - 保持長連線，雙向轉發 JSON-RPC 訊息
 * - 按行分割（newline-delimited JSON-RPC）
 * - 自動重連 + 錯誤碼對照表
 * - 直到 stdin EOF 或 TCP 斷開才退出
 */

const net = require('net');
const path = require('path');
const fs = require('fs');

// ── 配置讀取 ──
function loadConfig() {
  // 允許透過環境變數覆蓋
  const host = process.env.SKETCHUP_MCP_HOST || '127.0.0.1';
  const port = parseInt(process.env.SKETCHUP_MCP_PORT, 10) || 9876;
  const maxReconnectAttempts = parseInt(process.env.SKETCHUP_MCP_MAX_RECONNECT, 10) || 10;
  const reconnectBaseMs = parseInt(process.env.SKETCHUP_MCP_RECONNECT_BASE_MS, 10) || 1000;
  const reconnectMaxMs = parseInt(process.env.SKETCHUP_MCP_RECONNECT_MAX_MS, 10) || 30000;
  const reconnectJitter = parseFloat(process.env.SKETCHUP_MCP_RECONNECT_JITTER) || 0.2;

  // 嘗試從 workspaceFolder 載入配置（如果是透過 VS Code/Cursor 啟動）
  let workspaceConfig = null;
  if (process.env.VSCODE_WORKSPACE_FOLDER) {
    const configPath = path.join(process.env.VSCODE_WORKSPACE_FOLDER, '.cursor', 'mcp.json');
    if (fs.existsSync(configPath)) {
      try {
        workspaceConfig = JSON.parse(fs.readFileSync(configPath, 'utf8'));
      } catch (e) {
        // 忽略配置讀取錯誤
      }
    }
  }

  return {
    host,
    port,
    maxReconnectAttempts,
    reconnectBaseMs,
    reconnectMaxMs,
    reconnectJitter,
    workspaceConfig
  };
}

const CONFIG = loadConfig();

const TCP_HOST = CONFIG.host;
const TCP_PORT = CONFIG.port;
const MAX_RECONNECT_ATTEMPTS = CONFIG.maxReconnectAttempts;
const RECONNECT_BASE_MS = CONFIG.reconnectBaseMs;
const RECONNECT_MAX_MS = CONFIG.reconnectMaxMs;
const RECONNECT_JITTER = CONFIG.reconnectJitter;

// ── 錯誤碼對照表（JSON-RPC 2.0 + 常見橋接錯誤） ──
const ERROR_CODES = {
  // JSON-RPC 2.0 標準
  '-32700': 'Parse error',
  '-32600': 'Invalid Request',
  '-32601': 'Method not found',
  '-32602': 'Invalid params',
  '-32603': 'Internal error',
  // 自訂橋接錯誤（>= -32000 為實作保留區間）
  '-32000': 'Bridge: TCP connection failed',
  '-32001': 'Bridge: Connection refused (SketchUp server not running?)',
  '-32002': 'Bridge: Connection reset by peer',
  '-32003': 'Bridge: Connection timed out',
  '-32004': 'Bridge: Max reconnect attempts exceeded',
  '-32005': 'Bridge: stdin closed unexpectedly',
  '-32006': 'Bridge: stdout write failed',
};

let tcpBuffer = '';
let stdinBuffer = '';
let reconnectAttempts = 0;
let isShuttingDown = false;
let hasConnectedOnce = false;

const tcpClient = new net.Socket();

// 設定 socket 選項
tcpClient.setKeepAlive(true, 30000);
tcpClient.setNoDelay(true);

// ── 連線到 SketchUp Ruby Server ──
function connect() {
  if (isShuttingDown) return;

  tcpClient.connect(TCP_PORT, TCP_HOST, () => {
    console.error(`[bridge] Connected to SketchUp MCP on ${TCP_HOST}:${TCP_PORT}`);
    reconnectAttempts = 0;
    hasConnectedOnce = true;
  });
}

function scheduleReconnect(err) {
  if (isShuttingDown) return;

  reconnectAttempts++;
  if (reconnectAttempts > MAX_RECONNECT_ATTEMPTS) {
    console.error(`[bridge] Max reconnect attempts (${MAX_RECONNECT_ATTEMPTS}) exceeded. Exiting.`);
    process.exit(1);
  }

  const base = Math.min(RECONNECT_BASE_MS * Math.pow(2, reconnectAttempts - 1), RECONNECT_MAX_MS);
  const jitter = base * RECONNECT_JITTER * (Math.random() * 2 - 1);
  const delay = Math.floor(base + jitter);

  const code = err?.code ? String(err.code) : 'UNKNOWN';
  const errorMap = { 'ECONNREFUSED': '-32001', 'ECONNRESET': '-32002', 'ETIMEDOUT': '-32003' };
  const errKey = errorMap[code] || '-32000';
  const desc = ERROR_CODES[errKey] || `TCP error: ${err?.message || 'Unknown'}`;

  const prefix = hasConnectedOnce ? '[bridge] Reconnecting' : '[bridge] Connection failed';
  console.error(`${prefix} — ${desc} — retrying in ${delay}ms (attempt ${reconnectAttempts}/${MAX_RECONNECT_ATTEMPTS})`);

  setTimeout(connect, delay);
}

// ── TCP 事件 ──
tcpClient.on('data', (chunk) => {
  tcpBuffer += chunk.toString('utf8');
  const lines = tcpBuffer.split('\n');
  tcpBuffer = lines.pop() || '';
  for (const line of lines) {
    if (line.trim()) {
      try {
        // 嘗試解析並重新序列化以確保格式正確
        const parsed = JSON.parse(line);
        process.stdout.write(JSON.stringify(parsed) + '\n');
      } catch (e) {
        // 如果不是合法 JSON，直接轉發
        process.stdout.write(line + '\n');
      }
    }
  }
});

tcpClient.on('close', (hadError) => {
  if (isShuttingDown) return;
  console.error(`[bridge] TCP connection closed${hadError ? ' (with error)' : ''}`);
  scheduleReconnect({ code: hadError ? 'ECONNRESET' : undefined });
});

tcpClient.on('error', (err) => {
  if (isShuttingDown) return;

  // 僅記錄錯誤，close 事件會再觸發並處理重連
  const code = err.code || 'UNKNOWN';
  const errorMap = { 'ECONNREFUSED': '-32001', 'ECONNRESET': '-32002', 'ETIMEDOUT': '-32003' };
  const errKey = errorMap[code] || '-32000';
  const desc = ERROR_CODES[errKey] || `TCP error: ${err.message}`;
  console.error(`[bridge] ${desc}`);
});

tcpClient.on('connect', () => {
  console.error('[bridge] TCP connection established');
});

// ── stdin → TCP ──
process.stdin.setEncoding('utf8');

process.stdin.on('data', (chunk) => {
  stdinBuffer += chunk;
  const lines = stdinBuffer.split('\n');
  stdinBuffer = lines.pop() || '';
  for (const line of lines) {
    if (line.trim()) {
      if (!tcpClient.write(line + '\n')) {
        // 背壓：等待 drain
        tcpClient.once('drain', () => {});
      }
    }
  }
});

process.stdin.on('end', () => {
  // stdin 結束 → 關閉 TCP 寫入端，但等待 TCP 回應
  console.error('[bridge] stdin closed, shutting down...');
  isShuttingDown = true;
  tcpClient.end();
});

process.stdin.on('error', (err) => {
  console.error(`[bridge] stdin error: ${err.message}`);
  isShuttingDown = true;
  tcpClient.destroy();
  process.exit(1);
});

// ── 訊號優雅關閉 ──
['SIGINT', 'SIGTERM', 'SIGHUP'].forEach((sig) => {
  process.on(sig, () => {
    console.error(`[bridge] Received ${sig}, shutting down...`);
    isShuttingDown = true;
    tcpClient.destroy();
    process.exit(0);
  });
});

// 未捕獲異常處理
process.on('uncaughtException', (err) => {
  console.error(`[bridge] Uncaught exception: ${err.message}\n${err.stack}`);
  isShuttingDown = true;
  tcpClient.destroy();
  process.exit(1);
});

process.on('unhandledRejection', (reason) => {
  console.error(`[bridge] Unhandled rejection: ${reason}`);
});

// 啟動
connect();
console.error('[bridge] Started, waiting for JSON-RPC messages...');
console.error(`[bridge] Config: host=${TCP_HOST}, port=${TCP_PORT}, maxReconnect=${MAX_RECONNECT_ATTEMPTS}`);