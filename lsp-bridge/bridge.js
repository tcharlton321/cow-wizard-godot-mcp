#!/usr/bin/env node
// TCP stdio bridge for Godot 4 GDScript LSP (tcp://127.0.0.1:6005)
// Filters gdscript_client/* notifications that violate LSP spec ordering.

const net = require('net');
const fs = require('fs');

const LOG_PATH = '/tmp/gdscript-lsp-bridge.log';
const log = (...args) => {
    const line = `[${new Date().toISOString()}] ${args.join(' ')}\n`;
    try { fs.appendFileSync(LOG_PATH, line); } catch {}
    process.stderr.write(line);
};

process.on('uncaughtException', (e) => { log('uncaughtException:', e.stack); process.exit(1); });
process.on('unhandledRejection', (e) => { log('unhandledRejection:', e); });

const GODOT_HOST = '127.0.0.1';
const GODOT_PORT = 6005;
const RECONNECT_MS = 2000;

let socket = null;
let ready = false;
let pending = [];

// Buffers for framing on each direction
let fromClientBuf = Buffer.alloc(0);
let fromGodotBuf = Buffer.alloc(0);

function write_to_godot(body) {
    const header = `Content-Length: ${Buffer.byteLength(body, 'utf8')}\r\n\r\n`;
    socket.write(header + body);
}

function write_to_client(body) {
    const header = `Content-Length: ${Buffer.byteLength(body, 'utf8')}\r\n\r\n`;
    process.stdout.write(header + body);
}

function parse_frames(buf, callback) {
    while (true) {
        const sep = buf.indexOf('\r\n\r\n');
        if (sep === -1) break;
        const header = buf.slice(0, sep).toString();
        const m = header.match(/Content-Length:\s*(\d+)/i);
        if (!m) { buf = buf.slice(sep + 4); continue; }
        const len = parseInt(m[1]);
        if (buf.length < sep + 4 + len) break;
        const body = buf.slice(sep + 4, sep + 4 + len).toString('utf8');
        buf = buf.slice(sep + 4 + len);
        callback(body);
    }
    return buf;
}

function is_godot_internal(body) {
    try {
        const msg = JSON.parse(body);
        return typeof msg.method === 'string' && msg.method.startsWith('gdscript_client/');
    } catch {
        return false;
    }
}

function connect() {
    log('connecting to Godot LSP...');
    socket = net.createConnection(GODOT_PORT, GODOT_HOST);

    socket.on('connect', () => {
        log('connected');
        ready = true;
        for (const msg of pending) write_to_godot(msg);
        pending = [];
    });

    socket.on('data', (chunk) => {
        fromGodotBuf = Buffer.concat([fromGodotBuf, chunk]);
        fromGodotBuf = parse_frames(fromGodotBuf, (body) => {
            const internal = is_godot_internal(body);
            log('godot→client:', internal ? '[filtered] ' : '', body.slice(0, 80));
            if (!internal) write_to_client(body);
        });
    });

    socket.on('close', () => {
        log('disconnected, reconnecting...');
        ready = false;
        socket = null;
        setTimeout(connect, RECONNECT_MS);
    });

    socket.on('error', (e) => {
        log('socket error:', e.message);
    });
}

// stdin: Content-Length framed LSP messages → Godot TCP
process.stdin.on('data', (chunk) => {
    fromClientBuf = Buffer.concat([fromClientBuf, chunk]);
    fromClientBuf = parse_frames(fromClientBuf, (body) => {
        log('client→godot:', body.slice(0, 80));
        if (ready) {
            write_to_godot(body);
        } else {
            pending.push(body);
        }
    });
});

process.stdin.on('end', () => { log('stdin closed, exiting'); process.exit(0); });

log('bridge starting, pid=' + process.pid);
connect();
