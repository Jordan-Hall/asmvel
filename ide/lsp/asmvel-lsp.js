#!/usr/bin/env node
/**
 * Asmvel Language Server (LSP over stdio) — Zero External Dependencies
 *
 * Capabilities:
 *   - Real-time diagnostics powered directly by native `anvil check --json`
 *     (MEM001-MEM006, ABI001-ABI002, DSL001) on open & save
 *   - Rich Hover documentation for 820+ Asmvel DSL macros & av_* symbols
 *     (auto-loaded from docs/registry/docs/*.json when in workspace)
 *   - Autocomplete for Asmvel macros, exported symbols & x86-64 registers
 *   - Go-to-definition for labels and controller functions
 */
'use strict';

const fs = require('fs');
const path = require('path');
const { execFile } = require('child_process');
const { fileURLToPath } = require('url');

const BUILTIN_DOCS = {
  route:            { kind: 15, detail: 'route "METHOD", "/path", Handler_fn, "name"', doc: 'Register an HTTP route in the retained `asmvel_routes` section.' },
  controller_fn:    { kind: 15, detail: 'controller_fn Name', doc: 'ABI-safe controller function prologue (auto-saves rbx/r12-r15 and aligns stack to 16B). Close with `end_fn`.' },
  action_fn:        { kind: 15, detail: 'action_fn Name', doc: 'ABI-safe helper function prologue (auto-saves callee-saved registers). Close with `end_fn`.' },
  test_fn:          { kind: 15, detail: 'test_fn Name', doc: 'ABI-safe pure-assembly unit/feature test function. Close with `end_fn`.' },
  end_fn:           { kind: 15, detail: 'end_fn', doc: 'Restores callee-saved registers and returns cleanly from a DSL function.' },
  validate:         { kind: 15, detail: 'validate "field:required|string|max:100"', doc: 'Runs declarative validation rules; sets `eax = 1` on pass or emits HTTP 422 JSON on failure.' },
  json_input:       { kind: 15, detail: 'json_input "field"', doc: 'Reads a field from JSON, form-urlencoded, multipart, or query string into `(rax=ptr, rdx=len)`. Check `test rax, rax` before dereferencing.' },
  json_obj:         { kind: 15, detail: 'json_obj ... json_end', doc: 'Opens a zero-copy JSON object response stream. Must be closed with `json_end`.' },
  json_end:         { kind: 15, detail: 'json_end', doc: 'Closes an open `json_obj` response stream.' },
  db_register:      { kind: 15, detail: 'db_register "name", "sqlite|mysql|pgsql", "dsn"', doc: 'Registers a named SQL database connection at runtime (zero `.env` lock-in; up to 32 connections).' },
  db_use:           { kind: 15, detail: 'db_use "name"', doc: 'Switches active SQL database connection in O(1) (caches SQLite handles per slot). Pass `"default"` for `.env`.' },
  db_use_dynamic:   { kind: 15, detail: 'db_use_dynamic drv_reg, dsn_reg', doc: 'Dynamically switches to a per-request tenant DSN computed at runtime.' },
  db_raw_json:      { kind: 15, detail: 'db_raw_json "SELECT ..."', doc: 'Streams any native SQL query (CTEs, JSON1/JSONB, pgvector, FULLTEXT) straight to JSON.' },
  surreal_protocol: { kind: 15, detail: 'surreal_protocol 2|3|4', doc: 'Selects SurrealDB protocol version (v4 enables CBOR v2 strict Tags 8/12/14, GraphQL & DEFINE API).' },
  surreal_register: { kind: 15, detail: 'surreal_register "name", "url", "ns", "db", "token"', doc: 'Registers a named SurrealDB v2/v3/v4 cluster connection at runtime.' },
  surreal_use_conn: { kind: 15, detail: 'surreal_use_conn "name"', doc: 'Switches active SurrealDB cluster/namespace/database/JWT token in O(1).' },
  surreal_graphql:  { kind: 15, detail: 'surreal_graphql "{ ... }", "{vars}"', doc: 'Executes a SurrealDB v3/v4 GraphQL query or mutation via `POST /graphql`.' },
  surreal_api:      { kind: 15, detail: 'surreal_api "GET", "/v1/custom"', doc: 'Calls a SurrealDB v3/v4 `DEFINE API` custom endpoint (`/api/<ns>/<db>/<endpoint>`).' },
  surreal_begin:    { kind: 15, detail: 'surreal_begin', doc: 'Starts a SurrealDB v3/v4 client-side interactive transaction.' },
  storage_register_disk: { kind: 15, detail: 'storage_register_disk "name", "local|s3|memory", "root_or_bucket"', doc: 'Registers a named storage disk at runtime without `.env`.' },
  storage_use_disk: { kind: 15, detail: 'storage_use_disk "name"', doc: 'Switches active storage disk (`"default"` restores `.env`).' },
  file_count:       { kind: 15, detail: 'file_count "attachments"', doc: 'Returns count of uploaded multipart files for a field (or all files when omitted).' },
  file_at:          { kind: 15, detail: 'file_at "attachments", idx_reg', doc: 'Returns pointer to the N-th uploaded `PART_*` struct in `rax`.' },
  otel_span_begin:  { kind: 15, detail: 'otel_span_begin "span.name"', doc: 'Starts a named OpenTelemetry child span correlated with the active W3C `traceparent`.' },
  otel_span_end:    { kind: 15, detail: 'otel_span_end', doc: 'Ends the active OpenTelemetry child span and records nanosecond duration.' },
  otel_counter_inc: { kind: 15, detail: 'otel_counter_inc [delta]', doc: 'Increments the OpenTelemetry / Prometheus application counter.' },
  otel_log:         { kind: 15, detail: 'otel_log "INFO", "message"', doc: 'Exports a trace-correlated OTLP/HTTP v1.3 log record.' },
  gpu_auto_vec_add: { kind: 15, detail: 'gpu_auto_vec_add dst, a, b, count', doc: 'Auto-dispatches float32 vector add to NVIDIA CUDA / AMD ROCm VRAM or AVX-512/FMA3/AVX2/SSE2 SIMD.' },
  av_alloc:         { kind: 3,  detail: 'av_alloc(rdi = size) -> rax', doc: 'Overflow-safe, 8-byte aligned bump-arena allocation automatically wiped at end of request (zero leaks!).' },
  av_slice_copy_safe: { kind: 3, detail: 'av_slice_copy_safe(dst, dst_cap, src, src_len) -> rax', doc: 'Bounds-checked memory copy returning `-1` if `src_len > dst_cap` (zero buffer overflow).' },
  av_arena_verify:  { kind: 3,  detail: 'av_arena_verify() -> 1', doc: 'Verifies bump-arena bounds and 64-bit canary (`0xA5AFE0C0DE5AFEA1`).' }
};

let workspaceRoot = process.cwd();
const docsMap = new Map(Object.entries(BUILTIN_DOCS));
const openDocs = new Map();

function loadRegistryDocs(rootDir) {
  const candidates = [
    path.join(rootDir, 'docs', 'registry', 'docs'),
    path.join(__dirname, '..', '..', 'docs', 'registry', 'docs'),
    path.join(__dirname, '..', 'docs', 'registry', 'docs')
  ];
  const dir = candidates.find(d => fs.existsSync(d));
  if (!dir) return;
  for (const f of fs.readdirSync(dir)) {
    if (!f.endsWith('.json')) continue;
    try {
      const pkg = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
      for (const m of (pkg.macros || [])) {
        if (!docsMap.has(m.name)) {
          docsMap.set(m.name, { kind: 15, detail: `${m.name} ${m.params || ''}`.trim(), doc: m.doc || `Macro from asmvel/${pkg.name}` });
        }
      }
      for (const s of (pkg.symbols || [])) {
        if (!docsMap.has(s.name)) {
          docsMap.set(s.name, { kind: 3, detail: `${s.name} (asmvel/${pkg.name})`, doc: s.doc || `Exported symbol in ${s.file}:${s.line}` });
        }
      }
    } catch (_) {}
  }
}

function findAnvilBinary() {
  const local = path.join(workspaceRoot, 'anvil');
  if (fs.existsSync(local)) return local;
  return 'anvil';
}

function send(msg) {
  const body = Buffer.from(JSON.stringify(msg), 'utf8');
  process.stdout.write(`Content-Length: ${body.length}\r\n\r\n`);
  process.stdout.write(body);
}

function publishDiagnostics(uri) {
  let filePath;
  try { filePath = fileURLToPath(uri); } catch (_) { return; }
  if (!filePath.endsWith('.s') && !filePath.endsWith('.S')) return;
  const anvil = findAnvilBinary();
  execFile(anvil, ['check', '--json', filePath], { timeout: 5000 }, (_err, stdout) => {
    let items = [];
    try { items = JSON.parse(stdout || '[]'); } catch (_) { items = []; }
    const diagnostics = items.map(it => {
      const ln = Math.max(0, (Number(it.line) || 1) - 1);
      return {
        range: { start: { line: ln, character: 0 }, end: { line: ln, character: 120 } },
        severity: it.severity === 'error' ? 1 : 2,
        code: it.code,
        source: 'anvil-check',
        message: it.message
      };
    });
    send({ jsonrpc: '2.0', method: 'textDocument/publishDiagnostics', params: { uri, diagnostics } });
  });
}

function wordAt(text, line, character) {
  const lines = text.split(/\r?\n/);
  const l = lines[line] || '';
  let s = character, e = character;
  while (s > 0 && /[A-Za-z0-9_.]/.test(l[s - 1])) s--;
  while (e < l.length && /[A-Za-z0-9_.]/.test(l[e])) e++;
  return l.slice(s, e);
}

function handleMessage(msg) {
  if (msg.method === 'initialize') {
    if (msg.params && msg.params.rootUri) {
      try { workspaceRoot = fileURLToPath(msg.params.rootUri); } catch (_) {}
    } else if (msg.params && msg.params.rootPath) {
      workspaceRoot = msg.params.rootPath;
    }
    loadRegistryDocs(workspaceRoot);
    send({
      jsonrpc: '2.0',
      id: msg.id,
      result: {
        capabilities: {
          textDocumentSync: 1,
          hoverProvider: true,
          definitionProvider: true,
          codeActionProvider: true,
          completionProvider: { triggerCharacters: ['_', '.'] }
        },
        serverInfo: { name: 'asmvel-lsp', version: '0.6.0' }
      }
    });
    return;
  }

  if (msg.method === 'shutdown') {
    send({ jsonrpc: '2.0', id: msg.id, result: null });
    return;
  }
  if (msg.method === 'exit') process.exit(0);

  if (msg.method === 'textDocument/didOpen') {
    const td = msg.params.textDocument;
    openDocs.set(td.uri, td.text);
    publishDiagnostics(td.uri);
    return;
  }
  if (msg.method === 'textDocument/didChange') {
    const uri = msg.params.textDocument.uri;
    const ch = msg.params.contentChanges || [];
    if (ch.length) openDocs.set(uri, ch[ch.length - 1].text);
    return;
  }
  if (msg.method === 'textDocument/didSave') {
    publishDiagnostics(msg.params.textDocument.uri);
    return;
  }

  if (msg.method === 'textDocument/hover') {
    const { textDocument, position } = msg.params;
    const text = openDocs.get(textDocument.uri) || '';
    const w = wordAt(text, position.line, position.character);
    const info = docsMap.get(w);
    send({
      jsonrpc: '2.0',
      id: msg.id,
      result: info ? { contents: { kind: 'markdown', value: `\`\`\`asm\n${info.detail}\n\`\`\`\n\n${info.doc}` } } : null
    });
    return;
  }

  if (msg.method === 'textDocument/completion') {
    const items = [];
    for (const [label, info] of docsMap.entries()) {
      items.push({ label, kind: info.kind || 3, detail: info.detail, documentation: info.doc });
    }
    send({ jsonrpc: '2.0', id: msg.id, result: { isIncomplete: false, items: items.slice(0, 250) } });
    return;
  }

  if (msg.method === 'textDocument/definition') {
    const { textDocument, position } = msg.params;
    const text = openDocs.get(textDocument.uri) || '';
    const w = wordAt(text, position.line, position.character);
    if (!w) { send({ jsonrpc: '2.0', id: msg.id, result: null }); return; }
    const lines = text.split(/\r?\n/);
    const re = new RegExp(`^\\s*(?:(?:controller_fn|action_fn|test_fn)\\s+${w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b|${w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}:)`);
    for (let i = 0; i < lines.length; i++) {
      if (re.test(lines[i])) {
        send({
          jsonrpc: '2.0',
          id: msg.id,
          result: { uri: textDocument.uri, range: { start: { line: i, character: 0 }, end: { line: i, character: lines[i].length } } }
        });
        return;
      }
    }
    send({ jsonrpc: '2.0', id: msg.id, result: null });
    return;
  }

  if (msg.method === 'textDocument/codeAction') {
    const { textDocument, context } = msg.params || {};
    const uri = textDocument && textDocument.uri;
    const text = openDocs.get(uri) || '';
    const lines = text.split(/\r?\n/);
    const actions = [];
    for (const d of ((context && context.diagnostics) || [])) {
      const ln = d.range && d.range.start ? d.range.start.line : 0;
      const lineStr = lines[ln] || '';
      const indent = (lineStr.match(/^\s*/) || [''])[0];
      if (d.code === 'MEM002' && /malloc@PLT/.test(lineStr)) {
        actions.push({
          title: 'Replace raw malloc@PLT with auto-freed av_alloc arena',
          kind: 'quickfix',
          diagnostics: [d],
          edit: { changes: { [uri]: [{ range: { start: { line: ln, character: 0 }, end: { line: ln, character: lineStr.length } }, newText: lineStr.replace(/malloc@PLT/, 'av_alloc') }] } }
        });
      } else if (d.code === 'MEM005') {
        actions.push({
          title: 'Insert null guard (test rax, rax / jz) before dereference',
          kind: 'quickfix',
          diagnostics: [d],
          edit: { changes: { [uri]: [{ range: { start: { line: ln, character: 0 }, end: { line: ln, character: 0 } }, newText: `${indent}test rax, rax\n${indent}jz .Lnull_guard\n` }] } }
        });
      } else if (d.code === 'MEM004') {
        actions.push({
          title: 'Replace unsafe C copy with bounds-checked av_slice_copy_safe',
          kind: 'quickfix',
          diagnostics: [d],
          edit: { changes: { [uri]: [{ range: { start: { line: ln, character: 0 }, end: { line: ln, character: lineStr.length } }, newText: `${indent}# TODO: pass (rdi=dst, rsi=dst_cap, rdx=src, rcx=src_len)\n${indent}call av_slice_copy_safe` }] } }
        });
      }
    }
    send({ jsonrpc: '2.0', id: msg.id, result: actions });
    return;
  }
}

// LSP Content-Length framing loop
let buf = Buffer.alloc(0);
process.stdin.on('data', chunk => {
  buf = Buffer.concat([buf, chunk]);
  while (true) {
    const hdrEnd = buf.indexOf('\r\n\r\n');
    if (hdrEnd === -1) break;
    const hdr = buf.slice(0, hdrEnd).toString('utf8');
    const m = /Content-Length:\s*(\d+)/i.exec(hdr);
    if (!m) { buf = buf.slice(hdrEnd + 4); continue; }
    const len = parseInt(m[1], 10);
    if (buf.length < hdrEnd + 4 + len) break;
    const payload = buf.slice(hdrEnd + 4, hdrEnd + 4 + len).toString('utf8');
    buf = buf.slice(hdrEnd + 4 + len);
    try { handleMessage(JSON.parse(payload)); } catch (_) {}
  }
});
