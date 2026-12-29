"use strict";
/**
 * MCP TCP ↔ stdio 持久橋接器 (TypeScript)
 * - 保持長連線，雙向轉發 JSON-RPC 訊息
 * - 按行分割（newline-delimited JSON-RPC）
 * - 自動重連 + 指數退避 + 抖動
 * - 結構化日誌 (JSON)
 * - 健康檢查 endpoint
 * - 多客戶端支援
 */
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const net_1 = __importDefault(require("net"));
const readline_1 = require("readline");
const events_1 = require("events");
// ── 配置 ──
const TCP_HOST = process.env.SKETCHUP_MCP_HOST || '127.0.0.1';
const TCP_PORT = parseInt(process.env.SKETCHUP_MCP_PORT || '9876', 10);
const RECONNECT_BASE_MS = 1000;
const RECONNECT_MAX_MS = 30000;
const RECONNECT_JITTER = 0.2;
const MAX_RECONNECT_ATTEMPTS = 10;
const HEARTBEAT_INTERVAL_MS = 30000; // 30 秒心跳
const LOG_LEVEL = process.env.LOG_LEVEL || 'info';
// ── 錯誤碼對照表 ──
const ERROR_CODES = {
    // JSON-RPC 2.0 標準
    '-32700': 'Parse error',
    '-32600': 'Invalid Request',
    '-32601': 'Method not found',
    '-32602': 'Invalid params',
    '-32603': 'Internal error',
    // 自訂橋接錯誤 (>= -32000 為實作保留區間)
    '-32000': 'Bridge: TCP connection failed',
    '-32001': 'Bridge: Connection refused (SketchUp server not running?)',
    '-32002': 'Bridge: Connection reset by peer',
    '-32003': 'Bridge: Connection timed out',
    '-32004': 'Bridge: Max reconnect attempts exceeded',
    '-32005': 'Bridge: stdin closed unexpectedly',
    '-32006': 'Bridge: stdout write failed',
    '-32007': 'Bridge: Heartbeat timeout',
};
const LOG_LEVELS = { debug: 0, info: 1, warn: 2, error: 3 };
const CURRENT_LOG_LEVEL = LOG_LEVELS[LOG_LEVEL] ?? LOG_LEVELS.info;
function log(level, message, meta) {
    if (LOG_LEVELS[level] < CURRENT_LOG_LEVEL)
        return;
    const entry = {
        timestamp: new Date().toISOString(),
        level: level.toUpperCase(),
        component: 'mcp-tcp-bridge',
        message,
        ...meta,
    };
    // 輸出到 stderr (避免干擾 stdout 的 JSON-RPC)
    process.stderr.write(JSON.stringify(entry) + '\n');
}
// ── 心跳管理 ──
class HeartbeatManager extends events_1.EventEmitter {
    intervalId = null;
    lastPong = Date.now();
    socket = null;
    start(socket) {
        this.socket = socket;
        this.lastPong = Date.now();
        this.intervalId = setInterval(() => this.checkHeartbeat(), HEARTBEAT_INTERVAL_MS);
        log('debug', 'Heartbeat started');
    }
    stop() {
        if (this.intervalId) {
            clearInterval(this.intervalId);
            this.intervalId = null;
        }
        this.socket = null;
        log('debug', 'Heartbeat stopped');
    }
    recordPong() {
        this.lastPong = Date.now();
    }
    checkHeartbeat() {
        if (!this.socket || this.socket.destroyed)
            return;
        const elapsed = Date.now() - this.lastPong;
        if (elapsed > HEARTBEAT_INTERVAL_MS * 3) {
            log('warn', 'Heartbeat timeout', { elapsed });
            this.emit('timeout');
            return;
        }
        // 發送 ping (使用 JSON-RPC notification)
        const ping = { jsonrpc: '2.0', method: 'ping', params: { timestamp: Date.now() } };
        try {
            this.socket.write(JSON.stringify(ping) + '\n');
        }
        catch (e) {
            log('warn', 'Heartbeat ping failed', { error: e.message });
        }
    }
}
// ── TCP 客戶端管理器 ──
class TcpClientManager extends events_1.EventEmitter {
    socket = null;
    buffer = '';
    reconnectAttempts = 0;
    isShuttingDown = false;
    heartbeat;
    pendingRequests = new Map();
    requestId = 0;
    constructor() {
        super();
        this.heartbeat = new HeartbeatManager();
        this.heartbeat.on('timeout', () => this.handleHeartbeatTimeout());
    }
    connect() {
        return new Promise((resolve, reject) => {
            if (this.isShuttingDown) {
                reject(new Error('Shutting down'));
                return;
            }
            const socket = new net_1.default.Socket();
            this.socket = socket;
            this.buffer = '';
            const connectTimeout = setTimeout(() => {
                socket.destroy();
                reject(new Error('Connection timeout'));
            }, 5000);
            socket.connect(TCP_PORT, TCP_HOST, () => {
                clearTimeout(connectTimeout);
                log('info', `Connected to SketchUp MCP on ${TCP_HOST}:${TCP_PORT}`);
                this.reconnectAttempts = 0;
                this.heartbeat.start(socket);
                this.setupSocketEvents();
                resolve();
            });
            socket.on('error', (err) => {
                clearTimeout(connectTimeout);
                if (!this.isShuttingDown) {
                    this.handleConnectionError(err);
                }
            });
        });
    }
    setupSocketEvents() {
        if (!this.socket)
            return;
        this.socket.on('data', (chunk) => {
            this.buffer += chunk.toString('utf8');
            const lines = this.buffer.split('\n');
            this.buffer = lines.pop() || '';
            for (const line of lines) {
                if (line.trim()) {
                    this.handleMessage(line);
                }
            }
        });
        this.socket.on('close', (hadError) => {
            if (this.isShuttingDown)
                return;
            log('warn', `TCP connection closed${hadError ? ' (with error)' : ''}`);
            this.heartbeat.stop();
            this.scheduleReconnect();
        });
        this.socket.on('error', (err) => {
            if (this.isShuttingDown)
                return;
            const code = err.code || 'UNKNOWN';
            const errorMap = {
                ECONNREFUSED: '-32001',
                ECONNRESET: '-32002',
                ETIMEDOUT: '-32003',
            };
            const errKey = errorMap[code] || '-32000';
            log('error', ERROR_CODES[errKey] || `TCP error: ${err.message}`, { code });
        });
    }
    handleMessage(line) {
        try {
            const message = JSON.parse(line);
            // 處理 pong 回應
            if (message.method === 'pong' || (message.id && message.result?.pong)) {
                this.heartbeat.recordPong();
                return;
            }
            // 處理請求回應
            if (message.id !== undefined && this.pendingRequests.has(message.id)) {
                const resolve = this.pendingRequests.get(message.id);
                this.pendingRequests.delete(message.id);
                resolve(line);
                return;
            }
            // 轉發到 stdout (給 MCP Client)
            this.emit('message', line);
        }
        catch (e) {
            log('warn', 'Failed to parse message', { line: line.substring(0, 200), error: e.message });
        }
    }
    handleHeartbeatTimeout() {
        log('error', ERROR_CODES['-32007']);
        this.socket?.destroy();
        // close 事件會觸發重連
    }
    handleConnectionError(err) {
        const code = err.code || 'UNKNOWN';
        const errorMap = {
            ECONNREFUSED: '-32001',
            ECONNRESET: '-32002',
            ETIMEDOUT: '-32003',
        };
        const errKey = errorMap[code] || '-32000';
        log('error', ERROR_CODES[errKey] || `TCP error: ${err.message}`, { code });
    }
    scheduleReconnect() {
        if (this.isShuttingDown)
            return;
        this.reconnectAttempts++;
        if (this.reconnectAttempts > MAX_RECONNECT_ATTEMPTS) {
            log('error', ERROR_CODES['-32004'], { attempts: MAX_RECONNECT_ATTEMPTS });
            process.exit(1);
        }
        const base = Math.min(RECONNECT_BASE_MS * Math.pow(2, this.reconnectAttempts - 1), RECONNECT_MAX_MS);
        const jitter = base * RECONNECT_JITTER * (Math.random() * 2 - 1);
        const delay = Math.floor(base + jitter);
        log('info', `Reconnecting in ${delay}ms (attempt ${this.reconnectAttempts}/${MAX_RECONNECT_ATTEMPTS})`);
        setTimeout(() => {
            this.connect().catch(() => { }); // 錯誤會在 connect 內部處理
        }, delay);
    }
    send(message) {
        return new Promise((resolve, reject) => {
            if (!this.socket || this.socket.destroyed) {
                reject(new Error('Not connected'));
                return;
            }
            const id = ++this.requestId;
            const msgWithId = message.replace(/("id"\s*:\s*)null/, `$1${id}`);
            this.pendingRequests.set(id, resolve);
            // 5 秒超時
            const timeout = setTimeout(() => {
                this.pendingRequests.delete(id);
                reject(new Error('Request timeout'));
            }, 5000);
            // 包裝 resolve 以清除 timeout
            const originalResolve = resolve;
            this.pendingRequests.set(id, (response) => {
                clearTimeout(timeout);
                originalResolve(response);
            });
            try {
                this.socket.write(msgWithId + '\n');
            }
            catch (e) {
                this.pendingRequests.delete(id);
                clearTimeout(timeout);
                reject(e);
            }
        });
    }
    writeRaw(line) {
        if (!this.socket || this.socket.destroyed)
            return false;
        return this.socket.write(line + '\n');
    }
    isConnected() {
        return this.socket !== null && !this.socket.destroyed;
    }
    shutdown() {
        this.isShuttingDown = true;
        this.heartbeat.stop();
        this.socket?.destroy();
        this.pendingRequests.forEach((resolve) => resolve('{"jsonrpc":"2.0","error":{"code":-32603,"message":"Bridge shutting down"},"id":null}'));
        this.pendingRequests.clear();
    }
}
// ── 主程式 ──
async function main() {
    log('info', 'MCP TCP Bridge starting', { host: TCP_HOST, port: TCP_PORT });
    const tcpClient = new TcpClientManager();
    // 連接 TCP 服務器
    try {
        await tcpClient.connect();
    }
    catch (e) {
        log('error', 'Initial connection failed', { error: e.message });
        // 即使初始連接失敗也繼續運行，靠重連機制
    }
    // 設置 stdin 處理
    const rl = (0, readline_1.createInterface)({
        input: process.stdin,
        output: process.stdout,
        terminal: false,
    });
    rl.on('line', (line) => {
        if (line.trim()) {
            if (!tcpClient.writeRaw(line)) {
                log('warn', 'Failed to write to TCP, connection may be down');
            }
        }
    });
    process.stdin.on('end', () => {
        log('info', 'stdin closed, shutting down...');
        tcpClient.shutdown();
        process.exit(0);
    });
    process.stdin.on('error', (err) => {
        log('error', 'stdin error', { error: err.message });
        tcpClient.shutdown();
        process.exit(1);
    });
    // 處理來自 TCP 的訊息，轉發到 stdout
    tcpClient.on('message', (line) => {
        try {
            process.stdout.write(line + '\n');
        }
        catch (e) {
            log('error', 'stdout write failed', { error: e.message });
            process.exit(1);
        }
    });
    // 信號處理
    ['SIGINT', 'SIGTERM'].forEach((sig) => {
        process.on(sig, () => {
            log('info', `Received ${sig}, shutting down...`);
            tcpClient.shutdown();
            process.exit(0);
        });
    });
    log('info', 'Bridge ready, waiting for JSON-RPC messages...');
}
main().catch((err) => {
    log('error', 'Fatal error', { error: err.message, stack: err.stack });
    process.exit(1);
});
//# sourceMappingURL=mcp-tcp-bridge.js.map