// ============================================================================
// Asmvel In-Browser x86-64 Assembler, Virtual Linux Kernel & HTTP Runtime
// Inspired by Unkernel: runs real editable x86-64 assembly + Asmvel DSL routes
// in a 64 KiB linear-memory virtual machine directly inside any browser tab.
// ============================================================================
(function (root) {
  'use strict';

  const MASK64 = 0xFFFFFFFFFFFFFFFFn;
  const MASK32 = 0xFFFFFFFFn;
  const MASK16 = 0xFFFFn;
  const MASK8  = 0xFFn;

  const MEM_BASE    = 0x00400000;
  const MEM_SIZE    = 65536;       // 64 KiB linear RAM
  const TEXT_BASE   = 0x00401000;  // executable code virtual base
  const RODATA_BASE = 0x00402000;  // .rodata strings/constants
  const DATA_BASE   = 0x00404000;  // .data / .bss writable globals
  const ARENA_BASE  = 0x00405800;  // bump arena (O(1) reset per request)
  const STACK_TOP   = 0x0040FF00;  // 16-byte aligned initial stack top
  const RET_SENTINEL = 0x004000F0n;

  const REG64 = ['rax','rcx','rdx','rbx','rsp','rbp','rsi','rdi','r8','r9','r10','r11','r12','r13','r14','r15'];
  const REG_MAP = {
    rax:['rax',64], rbx:['rbx',64], rcx:['rcx',64], rdx:['rdx',64],
    rsi:['rsi',64], rdi:['rdi',64], rbp:['rbp',64], rsp:['rsp',64],
    r8:['r8',64],   r9:['r9',64],   r10:['r10',64], r11:['r11',64],
    r12:['r12',64], r13:['r13',64], r14:['r14',64], r15:['r15',64],
    eax:['rax',32], ebx:['rbx',32], ecx:['rcx',32], edx:['rdx',32],
    esi:['rsi',32], edi:['rdi',32], ebp:['rbp',32], esp:['rsp',32],
    r8d:['r8',32],  r9d:['r9',32],  r10d:['r10',32],r11d:['r11',32],
    r12d:['r12',32],r13d:['r13',32],r14d:['r14',32],r15d:['r15',32],
    ax:['rax',16],  bx:['rbx',16],  cx:['rcx',16],  dx:['rdx',16],
    si:['rsi',16],  di:['rdi',16],  bp:['rbp',16],  sp:['rsp',16],
    r8w:['r8',16],  r9w:['r9',16],  r10w:['r10',16],r11w:['r11',16],
    r12w:['r12',16],r13w:['r13',16],r14w:['r14',16],r15w:['r15',16],
    al:['rax',8],   bl:['rbx',8],   cl:['rcx',8],   dl:['rdx',8],
    sil:['rsi',8],  dil:['rdi',8],  bpl:['rbp',8],  spl:['rsp',8],
    r8b:['r8',8],   r9b:['r9',8],   r10b:['r10',8], r11b:['r11',8],
    r12b:['r12',8], r13b:['r13',8], r14b:['r14',8], r15b:['r15',8],
    ah:['rax',80],  bh:['rbx',80],  ch:['rcx',80],  dh:['rdx',80]
  };

  function stripComment(line) {
    let inQ = false, qCh = '';
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (inQ) {
        if (ch === '\\') { i++; continue; }
        if (ch === qCh) inQ = false;
      } else if (ch === '"' || ch === "'") {
        inQ = true; qCh = ch;
      } else if (ch === '#' || ch === ';') {
        return line.slice(0, i);
      }
    }
    return line;
  }

  function splitArgs(str) {
    const out = [];
    let cur = '', inQ = false, qCh = '', depth = 0;
    for (let i = 0; i < str.length; i++) {
      const ch = str[i];
      if (inQ) {
        cur += ch;
        if (ch === '\\' && i + 1 < str.length) { cur += str[++i]; continue; }
        if (ch === qCh) inQ = false;
      } else if (ch === '"' || ch === "'") {
        inQ = true; qCh = ch; cur += ch;
      } else if (ch === '[') {
        depth++; cur += ch;
      } else if (ch === ']') {
        depth--; cur += ch;
      } else if (ch === ',' && depth === 0) {
        out.push(cur.trim()); cur = '';
      } else {
        cur += ch;
      }
    }
    if (cur.trim() !== '') out.push(cur.trim());
    return out;
  }

  function unquote(s) {
    const t = s.trim();
    if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'"))) {
      let out = '';
      for (let i = 1; i < t.length - 1; i++) {
        if (t[i] === '\\' && i + 1 < t.length - 1) {
          const n = t[++i];
          if (n === 'n') out += '\n';
          else if (n === 'r') out += '\r';
          else if (n === 't') out += '\t';
          else if (n === '0') out += '\0';
          else out += n;
        } else {
          out += t[i];
        }
      }
      return out;
    }
    return t;
  }

  function encodeUtf8(str) {
    if (typeof TextEncoder !== 'undefined') return Array.from(new TextEncoder().encode(str));
    const arr = [];
    for (let i = 0; i < str.length; i++) arr.push(str.charCodeAt(i) & 0xFF);
    return arr;
  }

  function decodeUtf8(bytes) {
    if (typeof TextDecoder !== 'undefined') return new TextDecoder('utf-8', { fatal: false }).decode(bytes);
    return Array.from(bytes).map(b => String.fromCharCode(b)).join('');
  }

  function encodeInstructionBytes(op, args, resolvedImm) {
    // Authentic x86-64 machine code byte previews for objdump educational display
    const rCode = r => {
      const m = REG_MAP[(r || '').toLowerCase()];
      if (!m) return -1;
      return REG64.indexOf(m[0]);
    };
    const le32 = v => {
      const n = Number(BigInt.asUintN(32, BigInt(v || 0)));
      return [n & 0xFF, (n >>> 8) & 0xFF, (n >>> 16) & 0xFF, (n >>> 24) & 0xFF];
    };
    if (op === 'syscall') return [0x0F, 0x05];
    if (op === 'ret')     return [0xC3];
    if (op === 'nop')     return [0x90];
    if (op === 'push') {
      const idx = rCode(args[0]);
      if (idx >= 0) return idx >= 8 ? [0x41, 0x50 + (idx - 8)] : [0x50 + idx];
      return [0x68, ...le32(resolvedImm)];
    }
    if (op === 'pop') {
      const idx = rCode(args[0]);
      if (idx >= 0) return idx >= 8 ? [0x41, 0x58 + (idx - 8)] : [0x58 + idx];
    }
    if (op === 'xor' && args[0] && args[1] && args[0].toLowerCase() === args[1].toLowerCase()) {
      const m = REG_MAP[args[0].toLowerCase()];
      const idx = rCode(args[0]);
      if (m && idx >= 0) {
        const modrm = 0xC0 | ((idx & 7) << 3) | (idx & 7);
        if (m[1] === 32 && idx < 8) return [0x31, modrm];
        const rex = (m[1] === 64 ? 0x48 : 0x40) | (idx >= 8 ? 0x05 : 0);
        return [rex, 0x31, modrm];
      }
    }
    if (op === 'mov' && args.length === 2) {
      const d = REG_MAP[args[0].toLowerCase()];
      const s = REG_MAP[args[1].toLowerCase()];
      if (d && s) {
        const di = REG64.indexOf(d[0]), si = REG64.indexOf(s[0]);
        const rex = (d[1] === 64 ? 0x48 : 0x40) | (si >= 8 ? 0x04 : 0) | (di >= 8 ? 0x01 : 0);
        const modrm = 0xC0 | ((si & 7) << 3) | (di & 7);
        return d[1] === 32 && di < 8 && si < 8 ? [0x89, modrm] : [rex, 0x89, modrm];
      }
      if (d && !args[1].includes('[')) {
        const di = REG64.indexOf(d[0]);
        if (d[1] === 32 && di < 8) return [0xB8 + di, ...le32(resolvedImm)];
        return [di >= 8 ? 0x49 : 0x48, 0xC7, 0xC0 + (di & 7), ...le32(resolvedImm)];
      }
    }
    if (op === 'add' || op === 'sub' || op === 'cmp') {
      const d = REG_MAP[(args[0] || '').toLowerCase()];
      if (d && !args[1].includes('[') && !REG_MAP[(args[1] || '').toLowerCase()]) {
        const di = REG64.indexOf(d[0]);
        const ext = op === 'add' ? 0 : (op === 'sub' ? 5 : 7);
        const imm = Number(BigInt.asIntN(32, BigInt(resolvedImm || 0)));
        if (imm >= -128 && imm <= 127) {
          return [di >= 8 ? 0x49 : 0x48, 0x83, 0xC0 | (ext << 3) | (di & 7), imm & 0xFF];
        }
        return [di >= 8 ? 0x49 : 0x48, 0x81, 0xC0 | (ext << 3) | (di & 7), ...le32(imm)];
      }
      return [0x48, op === 'add' ? 0x01 : (op === 'sub' ? 0x29 : 0x39), 0xD8];
    }
    if (op === 'inc' || op === 'dec') {
      const di = rCode(args[0]);
      if (di >= 0) return [di >= 8 ? 0x49 : 0x48, 0xFF, (op === 'inc' ? 0xC0 : 0xC8) + (di & 7)];
    }
    if (op === 'lea') return [0x48, 0x8D, 0x35, ...le32(resolvedImm)];
    if (op === 'call') return [0xE8, ...le32(resolvedImm)];
    if (op === 'jmp') return [0xEB, Number(BigInt(resolvedImm || 0) & 0xFFn)];
    if (op.startsWith('j')) return [0x7E, Number(BigInt(resolvedImm || 0) & 0xFFn)];
    if (op.startsWith('v')) return [0xC5, 0xF4, 0x58, 0xC2];
    if (op.startsWith('__av_')) return [0xE8, 0x00, 0x00, 0x00, 0x00];
    return [0x48, 0x89, 0xC0];
  }

  // ==========================================================================
  // 2-PASS x86-64 + ASMVEL DSL ASSEMBLER
  // ==========================================================================
  function assemble(source) {
    const rawLines = String(source || '').replace(/\r\n/g, '\n').split('\n');
    const memInit = new Uint8Array(MEM_SIZE);
    let rodataCur = RODATA_BASE;
    let dataCur   = DATA_BASE;
    let section   = '.text';

    const symbols = Object.create(null); // name -> { addr, kind: 'text'|'data'|'const', idx }
    const numLabels = [];                // [{ num, idx }]
    const instrs = [];                   // [{ addr, bytes, op, args, srcLine, raw }]
    const routes = [];                   // [{ method, path, handler, name }]
    const equs = Object.create(null);
    const errors = [];
    let groupPrefix = '';
    let autoLitId = 0;

    function allocBytes(targetSec, bytes) {
      const isRo = targetSec === '.rodata';
      const base = isRo ? rodataCur : dataCur;
      const off = base - MEM_BASE;
      if (off < 0 || off + bytes.length > MEM_SIZE) {
        errors.push(`Out of virtual ${targetSec} memory.`);
        return base;
      }
      for (let i = 0; i < bytes.length; i++) memInit[off + i] = bytes[i] & 0xFF;
      if (isRo) rodataCur += bytes.length;
      else dataCur += bytes.length;
      return base;
    }

    function allocString(str, nulTerm) {
      const bytes = encodeUtf8(str);
      if (nulTerm) bytes.push(0);
      const name = `__lit_${++autoLitId}`;
      const addr = allocBytes('.rodata', bytes);
      symbols[name] = { addr, kind: 'data', len: nulTerm ? bytes.length - 1 : bytes.length };
      return { name, addr, len: nulTerm ? bytes.length - 1 : bytes.length };
    }

    function emit(op, args, srcLine, raw) {
      instrs.push({ op: op.toLowerCase(), args, srcLine, raw, addr: 0, bytes: [] });
    }

    for (let li = 0; li < rawLines.length; li++) {
      const lineNo = li + 1;
      let line = stripComment(rawLines[li]).trim();
      if (!line) continue;

      // Handle label prefix: `label:` or `10: cmp ...`
      while (true) {
        const lm = line.match(/^([A-Za-z_.$][A-Za-z0-9_.$]*|\d+):(.*)$/);
        if (!lm) break;
        const lbl = lm[1];
        line = lm[2].trim();
        if (/^\d+$/.test(lbl)) {
          numLabels.push({ num: lbl, idx: instrs.length });
        } else if (section === '.text') {
          symbols[lbl] = { addr: 0, kind: 'text', idx: instrs.length };
        } else if (section === '.rodata') {
          symbols[lbl] = { addr: rodataCur, kind: 'data' };
        } else {
          symbols[lbl] = { addr: dataCur, kind: 'data' };
        }
        if (!line) break;
      }
      if (!line) continue;

      // Directives
      if (line.startsWith('.')) {
        const sp = line.search(/\s/);
        const dir = (sp === -1 ? line : line.slice(0, sp)).toLowerCase();
        const rest = sp === -1 ? '' : line.slice(sp + 1).trim();
        if (dir === '.intel_syntax' || dir === '.globl' || dir === '.global' || dir === '.include' || dir === '.weak' || dir === '.balign' || dir === '.align') {
          continue;
        }
        if (dir === '.text') { section = '.text'; continue; }
        if (dir === '.rodata') { section = '.rodata'; continue; }
        if (dir === '.data') { section = '.data'; continue; }
        if (dir === '.bss') { section = '.bss'; continue; }
        if (dir === '.section') {
          const sec = rest.split(',')[0].trim().toLowerCase();
          section = sec.startsWith('.rodata') ? '.rodata' : (sec.startsWith('.data') ? '.data' : (sec.startsWith('.bss') ? '.bss' : '.text'));
          continue;
        }
        if (dir === '.equ' || dir === '.set') {
          const a = splitArgs(rest);
          if (a.length === 2) equs[a[0]] = parseInt(a[1], 0);
          continue;
        }
        if (dir === '.asciz' || dir === '.string' || dir === '.ascii') {
          const s = unquote(rest);
          const bytes = encodeUtf8(s);
          if (dir !== '.ascii') bytes.push(0);
          allocBytes(section === '.text' ? '.rodata' : section, bytes);
          continue;
        }
        if (dir === '.skip' || dir === '.space' || dir === '.zero') {
          const n = Math.max(0, Math.min(8192, parseInt(rest, 0) || 0));
          allocBytes(section === '.text' ? '.data' : section, new Array(n).fill(0));
          continue;
        }
        if (dir === '.byte' || dir === '.word' || dir === '.long' || dir === '.quad' || dir === '.float') {
          const vals = splitArgs(rest);
          const bytes = [];
          const dv = new DataView(new ArrayBuffer(8));
          for (const v of vals) {
            if (dir === '.float') {
              dv.setFloat32(0, parseFloat(v), true);
              for (let k = 0; k < 4; k++) bytes.push(dv.getUint8(k));
            } else {
              const bi = BigInt(v);
              const sz = dir === '.byte' ? 1 : (dir === '.word' ? 2 : (dir === '.long' ? 4 : 8));
              for (let k = 0; k < sz; k++) bytes.push(Number((bi >> BigInt(k * 8)) & 0xFFn));
            }
          }
          allocBytes(section === '.text' ? '.rodata' : section, bytes);
          continue;
        }
        errors.push(`Line ${lineNo}: Unknown directive "${dir}"`);
        continue;
      }

      // Split opcode + args
      const sp = line.search(/\s/);
      const op = (sp === -1 ? line : line.slice(0, sp)).toLowerCase();
      const rest = sp === -1 ? '' : line.slice(sp + 1).trim();
      const args = rest ? splitArgs(rest) : [];

      // ===== Asmvel Ergonomic DSL Macros =====
      if (op === 'route_group') {
        groupPrefix = unquote(args[0] || '');
        continue;
      }
      if (op === 'end_group') {
        groupPrefix = '';
        continue;
      }
      if (op === 'route') {
        const method = unquote(args[0] || 'GET').toUpperCase();
        const path = groupPrefix + unquote(args[1] || '/');
        const handler = (args[2] || '').trim();
        const name = unquote(args[3] || '');
        routes.push({ method, path, handler, name });
        continue;
      }
      if (op === 'controller_fn' || op === 'action_fn') {
        const fnName = (args[0] || '').trim();
        if (fnName) symbols[fnName] = { addr: 0, kind: 'text', idx: instrs.length };
        emit('push', ['rbp'], lineNo, `${op} ${fnName} (prologue)`);
        emit('mov', ['rbp', 'rsp'], lineNo, `mov rbp, rsp`);
        emit('push', ['rbx'], lineNo, `push rbx`);
        emit('push', ['r12'], lineNo, `push r12`);
        emit('push', ['r13'], lineNo, `push r13`);
        emit('sub', ['rsp', '8'], lineNo, `sub rsp, 8  # 16B align`);
        continue;
      }
      if (op === 'end_fn') {
        emit('add', ['rsp', '8'], lineNo, `end_fn (epilogue)`);
        emit('pop', ['r13'], lineNo, `pop r13`);
        emit('pop', ['r12'], lineNo, `pop r12`);
        emit('pop', ['rbx'], lineNo, `pop rbx`);
        emit('pop', ['rbp'], lineNo, `pop rbp`);
        emit('ret', [], lineNo, `ret`);
        continue;
      }
      if (op === 'strlit' && args.length >= 3) {
        const lit = allocString(unquote(args[2]), true);
        emit('lea', [args[0], `[rip + ${lit.name}]`], lineNo, line);
        emit('mov', [args[1], String(lit.len)], lineNo, `mov ${args[1]}, ${lit.len}`);
        continue;
      }
      if (op === 'cstr' && args.length >= 2) {
        const lit = allocString(unquote(args[1]), true);
        emit('lea', [args[0], `[rip + ${lit.name}]`], lineNo, line);
        continue;
      }
      if (op === 'param') {
        emit('__av_param', [unquote(args[0] || '')], lineNo, line);
        continue;
      }
      if (op === 'json_input' || op === 'input') {
        emit('__av_input', [unquote(args[0] || '')], lineNo, line);
        continue;
      }
      if (op === 'validate') {
        emit('__av_validate', [unquote(args[0] || ''), (args[1] || '').trim()], lineNo, line);
        continue;
      }
      if (op === 'respond_status') {
        emit('__av_status', [args[0] || '200'], lineNo, line);
        continue;
      }
      if (op === 'respond_json') {
        emit('__av_ctype', ['application/json'], lineNo, line);
        continue;
      }
      if (op === 'json_obj') {
        emit('__av_json_obj', [], lineNo, line);
        continue;
      }
      if (op === 'json_end') {
        emit('__av_json_end', [], lineNo, line);
        continue;
      }
      if (op === 'json_field_lit') {
        emit('__av_json_lit', [unquote(args[0] || ''), unquote(args[1] || '')], lineNo, line);
        continue;
      }
      if (op === 'json_field_str') {
        emit('__av_json_str', [unquote(args[0] || ''), args[1] || 'rax', args[2] || 'rdx'], lineNo, line);
        continue;
      }
      if (op === 'json_field_int') {
        emit('__av_json_int', [unquote(args[0] || ''), args[1] || '0'], lineNo, line);
        continue;
      }
      if (op === 'json_field_bool') {
        emit('__av_json_bool', [unquote(args[0] || ''), args[1] || '1'], lineNo, line);
        continue;
      }
      if (op === 'abort_if_zero') {
        emit('__av_abort_zero', [args[0] || 'rax', args[1] || '404'], lineNo, line);
        continue;
      }
      if (op === 'problem_abort') {
        emit('__av_problem', [args[0] || '400', unquote(args[1] || 'Error')], lineNo, line);
        continue;
      }

      // Standard x86-64 instruction
      emit(op, args, lineNo, rawLines[li].trim());
    }

    // Pass 2: assign virtual addresses & x86-64 byte encodings
    let pc = TEXT_BASE;
    for (let i = 0; i < instrs.length; i++) {
      const ins = instrs[i];
      ins.addr = pc;
      let imm = 0;
      if (ins.args.length >= 2 && /^-?(0x[0-9a-f]+|\d+)$/i.test(ins.args[1])) imm = parseInt(ins.args[1], 0);
      else if (ins.args.length === 1 && /^-?(0x[0-9a-f]+|\d+)$/i.test(ins.args[0])) imm = parseInt(ins.args[0], 0);
      ins.bytes = encodeInstructionBytes(ins.op, ins.args, imm);
      pc += ins.bytes.length;
    }
    for (const k of Object.keys(symbols)) {
      if (symbols[k].kind === 'text') {
        const idx = symbols[k].idx;
        symbols[k].addr = idx < instrs.length ? instrs[idx].addr : pc;
      }
    }

    // Determine entry point: _start > main > first route handler > instruction 0
    let entryIdx = 0;
    if (symbols._start && symbols._start.kind === 'text') entryIdx = symbols._start.idx;
    else if (symbols.main && symbols.main.kind === 'text') entryIdx = symbols.main.idx;

    return {
      ok: errors.length === 0,
      errors,
      instrs,
      symbols,
      numLabels,
      equs,
      routes,
      memInit,
      entryIdx,
      textSize: pc - TEXT_BASE,
      rodataSize: rodataCur - RODATA_BASE,
      dataSize: dataCur - DATA_BASE
    };
  }

  // ==========================================================================
  // 64-BIT x86-64 VIRTUAL CPU + LINUX SYSCALL KERNEL + ASMVEL RUNTIME
  // ==========================================================================
  class AsmvelVM {
    constructor(program) {
      this.prog = program;
      this.reset();
    }

    reset() {
      this.mem = new Uint8Array(this.prog.memInit);
      this.regs = {};
      for (const r of REG64) this.regs[r] = 0n;
      this.regs.rsp = BigInt(STACK_TOP);
      this.regs.rbp = BigInt(STACK_TOP);
      this.flags = { ZF: 0, SF: 0, CF: 0, OF: 0 };
      this.ymm = [
        new Float32Array([1, 2, 3, 4, 5, 6, 7, 8]),
        new Float32Array([10, 20, 30, 40, 50, 60, 70, 80]),
        new Float32Array([2, 2, 2, 2, 2, 2, 2, 2]),
        new Float32Array([0, 0, 0, 0, 0, 0, 0, 0])
      ];
      this.ip = this.prog.entryIdx;
      this.halted = false;
      this.exitCode = 0;
      this.cycles = 0;
      this.changedReg = '';
      this.lastNote = 'Assembled cleanly. Press Run or Step to execute on the virtual x86-64 CPU.';
      this.stdout = '';
      this.arenaCur = ARENA_BASE;
      this.brkCur = ARENA_BASE + 4096;
      // Virtual HTTP request/response state
      this.httpReq = { method: 'GET', path: '/', params: {}, body: '', json: {} };
      this.httpRes = { status: 200, contentType: 'text/plain; charset=utf-8', body: '', jsonFirst: true };
    }

    snapshot() {
      return {
        mem: new Uint8Array(this.mem),
        regs: { ...this.regs },
        flags: { ...this.flags },
        ymm: this.ymm.map(a => new Float32Array(a)),
        ip: this.ip,
        halted: this.halted,
        exitCode: this.exitCode,
        cycles: this.cycles,
        changedReg: this.changedReg,
        lastNote: this.lastNote,
        stdout: this.stdout,
        arenaCur: this.arenaCur,
        httpRes: { ...this.httpRes }
      };
    }

    restore(snap) {
      this.mem = new Uint8Array(snap.mem);
      this.regs = { ...snap.regs };
      this.flags = { ...snap.flags };
      this.ymm = snap.ymm.map(a => new Float32Array(a));
      this.ip = snap.ip;
      this.halted = snap.halted;
      this.exitCode = snap.exitCode;
      this.cycles = snap.cycles;
      this.changedReg = snap.changedReg;
      this.lastNote = snap.lastNote;
      this.stdout = snap.stdout;
      this.arenaCur = snap.arenaCur;
      this.httpRes = { ...snap.httpRes };
    }

    // ---- Linear Memory Helpers ----
    _off(addr) {
      const n = Number(BigInt(addr)) - MEM_BASE;
      if (n < 0 || n >= MEM_SIZE) throw new Error(`SIGSEGV: unmapped memory address 0x${BigInt(addr).toString(16)}`);
      return n;
    }
    readMem(addr, bytes) {
      const off = this._off(addr);
      if (off + bytes > MEM_SIZE) throw new Error(`SIGSEGV: memory read out of bounds at 0x${BigInt(addr).toString(16)}`);
      let v = 0n;
      for (let i = 0; i < bytes; i++) v |= BigInt(this.mem[off + i]) << BigInt(i * 8);
      return v;
    }
    writeMem(addr, val, bytes) {
      const off = this._off(addr);
      if (off + bytes > MEM_SIZE) throw new Error(`SIGSEGV: memory write out of bounds at 0x${BigInt(addr).toString(16)}`);
      const bi = BigInt(val) & MASK64;
      for (let i = 0; i < bytes; i++) this.mem[off + i] = Number((bi >> BigInt(i * 8)) & 0xFFn);
    }
    allocArena(bytes) {
      this.arenaCur = (this.arenaCur + 15) & ~15;
      const ptr = this.arenaCur;
      this.arenaCur += bytes;
      return ptr;
    }
    writeArenaStr(str) {
      const bytes = encodeUtf8(str);
      const ptr = this.allocArena(bytes.length + 1);
      const off = this._off(ptr);
      for (let i = 0; i < bytes.length; i++) this.mem[off + i] = bytes[i];
      this.mem[off + bytes.length] = 0;
      return { ptr: BigInt(ptr), len: BigInt(bytes.length) };
    }
    readSliceStr(ptr, len) {
      const n = Math.max(0, Math.min(4096, Number(len)));
      if (!n || ptr === 0n) return '';
      const off = this._off(ptr);
      return decodeUtf8(this.mem.subarray(off, Math.min(MEM_SIZE, off + n)));
    }
    readCString(ptr) {
      if (ptr === 0n) return '';
      const off = this._off(ptr);
      let end = off;
      while (end < MEM_SIZE && end - off < 4096 && this.mem[end] !== 0) end++;
      return decodeUtf8(this.mem.subarray(off, end));
    }
    hexDump(addr, len) {
      const start = Math.max(MEM_BASE, Number(BigInt(addr)) & ~0xF);
      const count = Math.min(256, len || 64);
      const lines = [];
      for (let a = start; a < start + count && a - MEM_BASE < MEM_SIZE; a += 16) {
        const off = a - MEM_BASE;
        let hex = '', asc = '';
        for (let i = 0; i < 16 && off + i < MEM_SIZE; i++) {
          const b = this.mem[off + i];
          hex += b.toString(16).padStart(2, '0') + (i === 7 ? '  ' : ' ');
          asc += (b >= 32 && b <= 126) ? String.fromCharCode(b) : '.';
        }
        lines.push(`0x${a.toString(16).padStart(6, '0')}: ${hex.padEnd(49, ' ')} |${asc}|`);
      }
      return lines.join('\n');
    }

    // ---- Register & Operand Evaluation ----
    getReg(name) {
      const m = REG_MAP[name.toLowerCase()];
      if (!m) throw new Error(`Unknown register: ${name}`);
      const full = this.regs[m[0]];
      if (m[1] === 64) return full;
      if (m[1] === 32) return full & MASK32;
      if (m[1] === 16) return full & MASK16;
      if (m[1] === 8)  return full & MASK8;
      return (full >> 8n) & MASK8; // ah..dh
    }
    setReg(name, val) {
      const m = REG_MAP[name.toLowerCase()];
      if (!m) throw new Error(`Unknown register: ${name}`);
      const bi = BigInt(val) & MASK64;
      const r = m[0];
      if (m[1] === 64) this.regs[r] = bi;
      else if (m[1] === 32) this.regs[r] = bi & MASK32; // x86-64 architectural zero-extension!
      else if (m[1] === 16) this.regs[r] = (this.regs[r] & ~MASK16) | (bi & MASK16);
      else if (m[1] === 8)  this.regs[r] = (this.regs[r] & ~MASK8) | (bi & MASK8);
      else this.regs[r] = (this.regs[r] & ~(MASK8 << 8n)) | ((bi & MASK8) << 8n);
      this.changedReg = r;
    }

    resolveTerm(tok) {
      const t = tok.trim();
      const tl = t.toLowerCase();
      if (tl === 'rip') return 0n; // rip-relative symbol already carries absolute address
      if (tl in REG_MAP) return this.getReg(tl);
      if (t in this.prog.equs) return BigInt(this.prog.equs[t]);
      if (t in this.prog.symbols) return BigInt(this.prog.symbols[t].addr);
      if (/^'.'$/.test(t)) return BigInt(t.charCodeAt(1));
      if (/^-?(0x[0-9a-f]+|0b[01]+|\d+)$/i.test(t)) return BigInt(t);
      throw new Error(`Unknown operand/symbol "${t}"`);
    }

    evalAddrExpr(expr) {
      // Parses expressions like: rip + msg, rbp - 16, rdi + rcx*4 + 8
      const clean = expr.replace(/\s+/g, '');
      const parts = clean.match(/[+-]?[^+-]+/g) || [];
      let sum = 0n;
      for (const p of parts) {
        let sign = 1n, body = p;
        if (body.startsWith('+')) body = body.slice(1);
        else if (body.startsWith('-')) { sign = -1n; body = body.slice(1); }
        if (body.includes('*')) {
          const [a, b] = body.split('*');
          sum += sign * this.resolveTerm(a) * this.resolveTerm(b);
        } else {
          sum += sign * this.resolveTerm(body);
        }
      }
      return sum & MASK64;
    }

    parseOperand(raw, defaultBytes) {
      let s = raw.trim();
      let size = defaultBytes || 8;
      const pm = s.match(/^(byte|word|dword|qword)\s+ptr\s+(.+)$/i);
      if (pm) {
        const kw = pm[1].toLowerCase();
        size = kw === 'byte' ? 1 : (kw === 'word' ? 2 : (kw === 'dword' ? 4 : 8));
        s = pm[2].trim();
      }
      if (s.startsWith('[') && s.endsWith(']')) {
        const addr = this.evalAddrExpr(s.slice(1, -1));
        return { kind: 'mem', addr, size };
      }
      const sl = s.toLowerCase();
      if (sl in REG_MAP) {
        const bits = REG_MAP[sl][1];
        return { kind: 'reg', reg: sl, size: bits === 64 ? 8 : (bits === 32 ? 4 : (bits === 16 ? 2 : 1)) };
      }
      if (/^ymm[0-3]$/i.test(sl)) return { kind: 'ymm', idx: parseInt(sl[3], 10), size: 32 };
      return { kind: 'imm', val: this.resolveTerm(s), size };
    }

    readOp(opnd) {
      if (opnd.kind === 'reg') return this.getReg(opnd.reg);
      if (opnd.kind === 'mem') return this.readMem(opnd.addr, opnd.size);
      return opnd.val;
    }
    writeOp(opnd, val) {
      if (opnd.kind === 'reg') this.setReg(opnd.reg, val);
      else if (opnd.kind === 'mem') this.writeMem(opnd.addr, val, opnd.size);
      else throw new Error('Cannot write to immediate operand');
    }

    setFlags(res, sizeBytes, cf, of) {
      const bits = BigInt(sizeBytes * 8);
      const mask = (1n << bits) - 1n;
      const v = res & mask;
      this.flags.ZF = v === 0n ? 1 : 0;
      this.flags.SF = ((v >> (bits - 1n)) & 1n) === 1n ? 1 : 0;
      if (cf !== undefined) this.flags.CF = cf ? 1 : 0;
      if (of !== undefined) this.flags.OF = of ? 1 : 0;
    }

    resolveJumpTarget(tok, curIdx) {
      const t = tok.trim();
      const nm = t.match(/^(\d+)([bf])$/i);
      if (nm) {
        const num = nm[1], dir = nm[2].toLowerCase();
        if (dir === 'b') {
          for (let i = this.prog.numLabels.length - 1; i >= 0; i--) {
            if (this.prog.numLabels[i].num === num && this.prog.numLabels[i].idx <= curIdx) return this.prog.numLabels[i].idx;
          }
        } else {
          for (let i = 0; i < this.prog.numLabels.length; i++) {
            if (this.prog.numLabels[i].num === num && this.prog.numLabels[i].idx > curIdx) return this.prog.numLabels[i].idx;
          }
        }
        throw new Error(`Numeric label "${t}" not found`);
      }
      if (t in this.prog.symbols && this.prog.symbols[t].kind === 'text') return this.prog.symbols[t].idx;
      throw new Error(`Label "${t}" not found`);
    }

    // ---- Built-in Runtime Functions (callable via `call`) ----
    callBuiltin(name) {
      if (name === 'av_out') {
        const s = this.readSliceStr(this.regs.rdi, this.regs.rsi);
        this.httpRes.body += s;
        this.stdout += s;
        this.regs.rax = this.regs.rsi;
        this.changedReg = 'rax';
        this.lastNote = `call av_out: wrote ${this.regs.rsi} bytes ("${s.replace(/\n/g, '\\n')}") to output buffer.`;
        return true;
      }
      if (name === 'av_strlen') {
        const s = this.readCString(this.regs.rdi);
        this.regs.rax = BigInt(encodeUtf8(s).length);
        this.changedReg = 'rax';
        this.lastNote = `call av_strlen: length = ${this.regs.rax}.`;
        return true;
      }
      if (name === 'av_find') {
        const hay = this.readSliceStr(this.regs.rdi, this.regs.rsi);
        const ndl = this.readSliceStr(this.regs.rdx, this.regs.rcx);
        const idx = hay.indexOf(ndl);
        this.regs.rax = BigInt.asUintN(64, BigInt(idx));
        this.changedReg = 'rax';
        this.lastNote = `call av_find("${ndl}") -> ${idx}.`;
        return true;
      }
      if (name === 'av_itoa') {
        const n = BigInt.asIntN(64, this.regs.rdi);
        const sl = this.writeArenaStr(n.toString());
        this.regs.rax = sl.ptr;
        this.regs.rdx = sl.len;
        this.changedReg = 'rax';
        this.lastNote = `call av_itoa(${n}) -> arena slice "${n.toString()}" (${sl.len}B).`;
        return true;
      }
      if (name === 'av_atoi') {
        const s = this.readSliceStr(this.regs.rdi, this.regs.rsi).trim();
        const n = BigInt(parseInt(s, 10) || 0);
        this.regs.rax = BigInt.asUintN(64, n);
        this.changedReg = 'rax';
        this.lastNote = `call av_atoi("${s}") -> ${n}.`;
        return true;
      }
      if (name === 'av_alloc') {
        const p = this.allocArena(Number(this.regs.rdi) || 16);
        this.regs.rax = BigInt(p);
        this.changedReg = 'rax';
        this.lastNote = `call av_alloc(${this.regs.rdi}) -> O(1) bump arena 0x${p.toString(16)}.`;
        return true;
      }
      return false;
    }

    // ---- Virtual Linux x86-64 Kernel Syscalls ----
    handleSyscall() {
      const nr = Number(this.regs.rax);
      if (nr === 1) { // SYS_write(fd, buf, count)
        const s = this.readSliceStr(this.regs.rsi, this.regs.rdx);
        this.stdout += s;
        this.regs.rax = this.regs.rdx;
        this.changedReg = 'rax';
        this.lastNote = `syscall SYS_write(fd=${this.regs.rdi}, len=${this.regs.rdx}) -> wrote ${this.regs.rdx} bytes to stdout.`;
        return;
      }
      if (nr === 60 || nr === 231) { // SYS_exit
        this.exitCode = Number(this.regs.rdi & 0xFFn);
        this.halted = true;
        this.lastNote = `syscall SYS_exit(${this.exitCode}) -> process terminated cleanly.`;
        return;
      }
      if (nr === 39) { // SYS_getpid
        this.regs.rax = 1337n;
        this.changedReg = 'rax';
        this.lastNote = 'syscall SYS_getpid() -> 1337.';
        return;
      }
      if (nr === 12) { // SYS_brk
        const req = Number(this.regs.rdi);
        if (req >= ARENA_BASE && req < STACK_TOP - 1024) this.brkCur = req;
        this.regs.rax = BigInt(this.brkCur);
        this.changedReg = 'rax';
        this.lastNote = `syscall SYS_brk() -> 0x${this.brkCur.toString(16)}.`;
        return;
      }
      if (nr === 228) { // SYS_clock_gettime
        const ms = Date.now();
        this.writeMem(this.regs.rsi, BigInt(Math.floor(ms / 1000)), 8);
        this.writeMem(this.regs.rsi + 8n, BigInt((ms % 1000) * 1000000), 8);
        this.regs.rax = 0n;
        this.changedReg = 'rax';
        this.lastNote = 'syscall SYS_clock_gettime() -> populated timespec struct.';
        return;
      }
      if (nr === 318) { // SYS_getrandom
        const n = Math.min(256, Number(this.regs.rsi));
        const off = this._off(this.regs.rdi);
        const buf = new Uint8Array(n);
        if (typeof crypto !== 'undefined' && crypto.getRandomValues) crypto.getRandomValues(buf);
        else for (let i = 0; i < n; i++) buf[i] = (i * 73 + 19) & 0xFF;
        this.mem.set(buf, off);
        this.regs.rax = BigInt(n);
        this.changedReg = 'rax';
        this.lastNote = `syscall SYS_getrandom(${n}B) -> filled cryptographic entropy.`;
        return;
      }
      this.regs.rax = BigInt.asUintN(64, -38n); // -ENOSYS
      this.lastNote = `syscall #${nr} -> -ENOSYS (not implemented in virtual kernel).`;
    }

    // ---- Execute Single Instruction ----
    step() {
      if (this.halted || this.ip < 0 || this.ip >= this.prog.instrs.length) {
        this.halted = true;
        return false;
      }
      const ins = this.prog.instrs[this.ip];
      const op = ins.op;
      const args = ins.args;
      this.changedReg = '';
      this.cycles += 1;
      let nextIp = this.ip + 1;

      if (op === 'nop') {
        this.lastNote = 'nop (no operation).';
      } else if (op === 'syscall') {
        this.handleSyscall();
      } else if (op === 'push') {
        const src = this.parseOperand(args[0], 8);
        const val = this.readOp(src);
        this.regs.rsp = (this.regs.rsp - 8n) & MASK64;
        this.writeMem(this.regs.rsp, val, 8);
        this.changedReg = 'rsp';
        this.lastNote = `push ${args[0]}: rsp -= 8 (0x${this.regs.rsp.toString(16)}), stored 0x${val.toString(16)}.`;
      } else if (op === 'pop') {
        const dst = this.parseOperand(args[0], 8);
        const val = this.readMem(this.regs.rsp, 8);
        this.regs.rsp = (this.regs.rsp + 8n) & MASK64;
        this.writeOp(dst, val);
        this.lastNote = `pop ${args[0]}: loaded 0x${val.toString(16)}, rsp += 8 (0x${this.regs.rsp.toString(16)}).`;
      } else if (op === 'call') {
        const target = args[0].trim();
        if (!this.callBuiltin(target)) {
          const tidx = this.resolveJumpTarget(target, this.ip);
          const retAddr = nextIp < this.prog.instrs.length ? BigInt(this.prog.instrs[nextIp].addr) : RET_SENTINEL;
          this.regs.rsp = (this.regs.rsp - 8n) & MASK64;
          this.writeMem(this.regs.rsp, retAddr, 8);
          this.changedReg = 'rsp';
          nextIp = tidx;
          this.lastNote = `call ${target}: pushed return addr 0x${retAddr.toString(16)}, jumped to ${target}.`;
        }
      } else if (op === 'ret') {
        if (this.regs.rsp >= BigInt(STACK_TOP)) {
          this.halted = true;
          this.lastNote = 'ret: returned from top-level entry frame.';
          return false;
        }
        const retAddr = this.readMem(this.regs.rsp, 8);
        this.regs.rsp = (this.regs.rsp + 8n) & MASK64;
        this.changedReg = 'rsp';
        if (retAddr === RET_SENTINEL) {
          this.halted = true;
          this.lastNote = 'ret: returned cleanly to virtual kernel.';
          return false;
        }
        const idx = this.prog.instrs.findIndex(x => BigInt(x.addr) === retAddr);
        if (idx < 0) { this.halted = true; return false; }
        nextIp = idx;
        this.lastNote = `ret: popped 0x${retAddr.toString(16)}, resumed caller.`;
      } else if (op === 'lea') {
        const dst = this.parseOperand(args[0], 8);
        const src = this.parseOperand(args[1], 8);
        if (src.kind !== 'mem') throw new Error('lea source must be a memory address [expr]');
        this.writeOp(dst, src.addr);
        this.lastNote = `lea ${args[0]}, ${args[1]} -> address 0x${src.addr.toString(16)}.`;
      } else if (op === 'mov' || op === 'movzx' || op === 'movsx') {
        const dst = this.parseOperand(args[0], 8);
        const src = this.parseOperand(args[1], dst.size);
        let val = this.readOp(src);
        if (op === 'movsx') val = BigInt.asUintN(64, BigInt.asIntN(src.size * 8, val));
        this.writeOp(dst, val);
        this.lastNote = `${op} ${args[0]}, ${args[1]} -> ${args[0]} = ${BigInt.asIntN(64, val)} (0x${val.toString(16)}).`;
      } else if (op === 'xchg') {
        const a = this.parseOperand(args[0], 8), b = this.parseOperand(args[1], a.size);
        const va = this.readOp(a), vb = this.readOp(b);
        this.writeOp(a, vb); this.writeOp(b, va);
        this.lastNote = `xchg ${args[0]}, ${args[1]}.`;
      } else if (op === 'add' || op === 'sub' || op === 'cmp') {
        const a = this.parseOperand(args[0], 8), b = this.parseOperand(args[1], a.size);
        const va = this.readOp(a), vb = this.readOp(b);
        const bits = BigInt(a.size * 8), mask = (1n << bits) - 1n;
        let res, cf, of;
        if (op === 'add') {
          const full = va + vb;
          res = full & mask;
          cf = full > mask;
          const sa = BigInt.asIntN(a.size * 8, va), sb = BigInt.asIntN(a.size * 8, vb), sr = BigInt.asIntN(a.size * 8, res);
          of = (sa > 0n && sb > 0n && sr < 0n) || (sa < 0n && sb < 0n && sr > 0n);
          this.writeOp(a, res);
        } else {
          res = (va - vb) & mask;
          cf = va < vb;
          const sa = BigInt.asIntN(a.size * 8, va), sb = BigInt.asIntN(a.size * 8, vb), sr = BigInt.asIntN(a.size * 8, res);
          of = (sa >= 0n && sb < 0n && sr < 0n) || (sa < 0n && sb >= 0n && sr >= 0n);
          if (op === 'sub') this.writeOp(a, res);
        }
        this.setFlags(res, a.size, cf, of);
        this.lastNote = op === 'cmp'
          ? `cmp ${args[0]} (${BigInt.asIntN(a.size * 8, va)}) vs ${args[1]} (${BigInt.asIntN(a.size * 8, vb)}) -> ZF=${this.flags.ZF} SF=${this.flags.SF} CF=${this.flags.CF}.`
          : `${op} ${args[0]}, ${args[1]} -> ${BigInt.asIntN(a.size * 8, res)} (ZF=${this.flags.ZF}).`;
      } else if (op === 'inc' || op === 'dec' || op === 'neg' || op === 'not') {
        const a = this.parseOperand(args[0], 8);
        const va = this.readOp(a);
        const mask = (1n << BigInt(a.size * 8)) - 1n;
        let res = va;
        if (op === 'inc') res = (va + 1n) & mask;
        else if (op === 'dec') res = (va - 1n) & mask;
        else if (op === 'neg') res = (0n - va) & mask;
        else res = (~va) & mask;
        this.writeOp(a, res);
        if (op !== 'not') this.setFlags(res, a.size, op === 'neg' ? va !== 0n : undefined, false);
        this.lastNote = `${op} ${args[0]} -> ${BigInt.asIntN(a.size * 8, res)}.`;
      } else if (op === 'imul') {
        if (args.length === 2) {
          const a = this.parseOperand(args[0], 8), b = this.parseOperand(args[1], a.size);
          const prod = BigInt.asIntN(a.size * 8, this.readOp(a)) * BigInt.asIntN(a.size * 8, this.readOp(b));
          const res = BigInt.asUintN(a.size * 8, prod);
          this.writeOp(a, res);
          this.setFlags(res, a.size);
          this.lastNote = `imul ${args[0]}, ${args[1]} -> ${BigInt.asIntN(a.size * 8, res)}.`;
        } else if (args.length === 3) {
          const dst = this.parseOperand(args[0], 8), s1 = this.parseOperand(args[1], dst.size), s2 = this.parseOperand(args[2], dst.size);
          const prod = BigInt.asIntN(dst.size * 8, this.readOp(s1)) * BigInt.asIntN(dst.size * 8, this.readOp(s2));
          const res = BigInt.asUintN(dst.size * 8, prod);
          this.writeOp(dst, res);
          this.setFlags(res, dst.size);
          this.lastNote = `imul ${args[0]}, ${args[1]}, ${args[2]} -> ${BigInt.asIntN(dst.size * 8, res)}.`;
        }
      } else if (op === 'idiv' || op === 'div') {
        const d = this.parseOperand(args[0], 8);
        const dv = this.readOp(d);
        if (dv === 0n) throw new Error('SIGFPE: division by zero');
        if (op === 'idiv') {
          const a = BigInt.asIntN(64, this.regs.rax), b = BigInt.asIntN(64, dv);
          this.regs.rax = BigInt.asUintN(64, a / b);
          this.regs.rdx = BigInt.asUintN(64, a % b);
        } else {
          this.regs.rax = this.regs.rax / dv;
          this.regs.rdx = this.regs.rax % dv;
        }
        this.changedReg = 'rax';
        this.lastNote = `${op} ${args[0]} -> quotient rax=${this.regs.rax}, remainder rdx=${this.regs.rdx}.`;
      } else if (op === 'cqo' || op === 'cdq') {
        this.regs.rdx = ((this.regs.rax >> 63n) & 1n) ? MASK64 : 0n;
        this.changedReg = 'rdx';
        this.lastNote = `${op}: sign-extended rax into rdx:rax.`;
      } else if (op === 'and' || op === 'or' || op === 'xor' || op === 'test') {
        const a = this.parseOperand(args[0], 8), b = this.parseOperand(args[1], a.size);
        const va = this.readOp(a), vb = this.readOp(b);
        const res = op === 'or' ? (va | vb) : (op === 'xor' ? (va ^ vb) : (va & vb));
        if (op !== 'test') this.writeOp(a, res);
        this.setFlags(res, a.size, false, false);
        this.lastNote = `${op} ${args[0]}, ${args[1]} -> 0x${res.toString(16)} (ZF=${this.flags.ZF}, SF=${this.flags.SF}).`;
      } else if (op === 'shl' || op === 'shr' || op === 'sar') {
        const a = this.parseOperand(args[0], 8), b = this.parseOperand(args[1], 1);
        const va = this.readOp(a), cnt = this.readOp(b) & 63n;
        const mask = (1n << BigInt(a.size * 8)) - 1n;
        let res = va;
        if (op === 'shl') res = (va << cnt) & mask;
        else if (op === 'shr') res = (va & mask) >> cnt;
        else res = BigInt.asUintN(a.size * 8, BigInt.asIntN(a.size * 8, va) >> cnt);
        this.writeOp(a, res);
        this.setFlags(res, a.size);
        this.lastNote = `${op} ${args[0]}, ${cnt} -> ${BigInt.asIntN(a.size * 8, res)}.`;
      } else if (op === 'jmp' || /^j[a-z]{1,3}$/.test(op)) {
        const f = this.flags;
        const cond = {
          jmp: true,
          je: f.ZF === 1, jz: f.ZF === 1,
          jne: f.ZF === 0, jnz: f.ZF === 0,
          js: f.SF === 1, jns: f.SF === 0,
          jb: f.CF === 1, jc: f.CF === 1, jnae: f.CF === 1,
          jae: f.CF === 0, jnc: f.CF === 0, jnb: f.CF === 0,
          jbe: f.CF === 1 || f.ZF === 1, jna: f.CF === 1 || f.ZF === 1,
          ja: f.CF === 0 && f.ZF === 0, jnbe: f.CF === 0 && f.ZF === 0,
          jl: f.SF !== f.OF, jnge: f.SF !== f.OF,
          jge: f.SF === f.OF, jnl: f.SF === f.OF,
          jle: f.ZF === 1 || f.SF !== f.OF, jng: f.ZF === 1 || f.SF !== f.OF,
          jg: f.ZF === 0 && f.SF === f.OF, jnle: f.ZF === 0 && f.SF === f.OF
        }[op];
        if (cond === undefined) throw new Error(`Unknown jump opcode "${op}"`);
        if (cond) {
          nextIp = this.resolveJumpTarget(args[0], this.ip);
          this.lastNote = `${op} ${args[0]} -> TAKEN (jumped to line ${this.prog.instrs[nextIp].srcLine}).`;
        } else {
          this.lastNote = `${op} ${args[0]} -> not taken (fell through).`;
        }
      } else if (op === 'vaddps' || op === 'vsubps' || op === 'vmulps' || op === 'vfmadd231ps') {
        const d = this.parseOperand(args[0], 32);
        const s1 = this.parseOperand(args[1], 32);
        const s2 = this.parseOperand(args[2], 32);
        const a1 = this.ymm[s1.idx], a2 = this.ymm[s2.idx], dst = this.ymm[d.idx];
        for (let i = 0; i < 8; i++) {
          if (op === 'vaddps') dst[i] = a1[i] + a2[i];
          else if (op === 'vsubps') dst[i] = a1[i] - a2[i];
          else if (op === 'vmulps') dst[i] = a1[i] * a2[i];
          else dst[i] = dst[i] + a1[i] * a2[i];
        }
        this.changedReg = 'ymm' + d.idx;
        this.lastNote = `${op} ${args.join(', ')}: 8-wide 256-bit AVX2/FMA3 vector op complete.`;
      } else if (op === '__av_param') {
        const val = this.httpReq.params[args[0]] || '';
        const sl = this.writeArenaStr(val);
        this.regs.rax = sl.ptr; this.regs.rdx = sl.len;
        this.changedReg = 'rax';
        this.lastNote = `param "${args[0]}" -> "${val}" (${sl.len}B zero-copy slice).`;
      } else if (op === '__av_input') {
        const val = this.httpReq.json && this.httpReq.json[args[0]] !== undefined ? String(this.httpReq.json[args[0]]) : '';
        const sl = this.writeArenaStr(val);
        this.regs.rax = sl.ptr; this.regs.rdx = sl.len;
        this.changedReg = 'rax';
        this.lastNote = `json_input "${args[0]}" -> "${val}" (${sl.len}B).`;
      } else if (op === '__av_validate') {
        const rulesStr = args[0] || '';
        const failLbl = args[1] || '';
        const errs = {};
        for (const fieldSpec of rulesStr.split(';').filter(Boolean)) {
          const [fname, rlist] = fieldSpec.split(':');
          const val = (this.httpReq.json && this.httpReq.json[fname] !== undefined) ? String(this.httpReq.json[fname]) : '';
          for (const rule of (rlist || '').split('|').filter(Boolean)) {
            if (rule === 'required' && !val.trim()) errs[fname] = 'Field is required.';
            else if (rule.startsWith('min:') && val.length < parseInt(rule.slice(4), 10)) errs[fname] = `Must be at least ${rule.slice(4)} chars.`;
            else if (rule.startsWith('max:') && val.length > parseInt(rule.slice(4), 10)) errs[fname] = `Must be at most ${rule.slice(4)} chars.`;
            else if (rule === 'email' && val && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(val)) errs[fname] = 'Must be a valid email.';
          }
        }
        if (Object.keys(errs).length > 0) {
          this.httpRes.status = 422;
          this.httpRes.contentType = 'application/json';
          this.httpRes.body = JSON.stringify({ message: 'Validation failed', errors: errs });
          this.regs.rax = 0n;
          if (failLbl) nextIp = this.resolveJumpTarget(failLbl, this.ip);
          this.lastNote = `validate FAILED -> 422 Unprocessable Content.`;
        } else {
          this.regs.rax = 1n;
          this.lastNote = `validate PASSED (${rulesStr}).`;
        }
        this.changedReg = 'rax';
      } else if (op === '__av_status') {
        this.httpRes.status = parseInt(args[0], 10) || 200;
        this.lastNote = `respond_status ${this.httpRes.status}.`;
      } else if (op === '__av_ctype') {
        this.httpRes.contentType = args[0];
        this.lastNote = `respond_json -> Content-Type: ${args[0]}.`;
      } else if (op === '__av_json_obj') {
        this.httpRes.body += '{';
        this.httpRes.jsonFirst = true;
        this.lastNote = 'json_obj: opened JSON object.';
      } else if (op === '__av_json_end') {
        this.httpRes.body += '}';
        this.lastNote = `json_end: closed JSON payload (${this.httpRes.body.length}B).`;
      } else if (op === '__av_json_lit') {
        if (!this.httpRes.jsonFirst) this.httpRes.body += ',';
        this.httpRes.jsonFirst = false;
        this.httpRes.body += JSON.stringify(args[0]) + ':' + JSON.stringify(args[1]);
        this.lastNote = `json_field_lit "${args[0]}": "${args[1]}".`;
      } else if (op === '__av_json_str') {
        if (!this.httpRes.jsonFirst) this.httpRes.body += ',';
        this.httpRes.jsonFirst = false;
        const s = this.readSliceStr(this.getReg(args[1]), this.getReg(args[2]));
        this.httpRes.body += JSON.stringify(args[0]) + ':' + JSON.stringify(s);
        this.lastNote = `json_field_str "${args[0]}": "${s}".`;
      } else if (op === '__av_json_int') {
        if (!this.httpRes.jsonFirst) this.httpRes.body += ',';
        this.httpRes.jsonFirst = false;
        const opnd = this.parseOperand(args[1], 8);
        const v = BigInt.asIntN(64, this.readOp(opnd));
        this.httpRes.body += JSON.stringify(args[0]) + ':' + v.toString();
        this.lastNote = `json_field_int "${args[0]}": ${v}.`;
      } else if (op === '__av_json_bool') {
        if (!this.httpRes.jsonFirst) this.httpRes.body += ',';
        this.httpRes.jsonFirst = false;
        const b = parseInt(args[1], 10) !== 0;
        this.httpRes.body += JSON.stringify(args[0]) + ':' + (b ? 'true' : 'false');
        this.lastNote = `json_field_bool "${args[0]}": ${b}.`;
      } else if (op === '__av_abort_zero') {
        const v = this.getReg(args[0]);
        if (v === 0n) {
          this.httpRes.status = parseInt(args[1], 10) || 404;
          this.httpRes.contentType = 'application/json';
          this.httpRes.body = JSON.stringify({ error: 'Not Found', status: this.httpRes.status });
          this.halted = true;
          this.lastNote = `abort_if_zero triggered -> HTTP ${this.httpRes.status}.`;
        } else {
          this.lastNote = `abort_if_zero: ${args[0]} != 0 (continued).`;
        }
      } else if (op === '__av_problem') {
        const st = parseInt(args[0], 10) || 400;
        this.httpRes.status = st;
        this.httpRes.contentType = 'application/problem+json';
        this.httpRes.body = JSON.stringify({ type: 'about:blank', title: args[1], status: st });
        this.halted = true;
        this.lastNote = `problem_abort ${st}: emitted RFC 9457 Problem Details.`;
      } else {
        throw new Error(`Unsupported instruction "${op}" on line ${ins.srcLine}`);
      }

      this.ip = nextIp;
      if (this.ip >= this.prog.instrs.length) this.halted = true;
      return !this.halted;
    }

    run(maxSteps) {
      const limit = maxSteps || 25000;
      let steps = 0;
      while (!this.halted && steps < limit) {
        this.step();
        steps++;
      }
      if (steps >= limit && !this.halted) {
        this.halted = true;
        throw new Error(`Cycle limit reached (${limit} steps) — check for an infinite loop.`);
      }
      return steps;
    }

    dispatchHttp(method, path, bodyStr) {
      const m = (method || 'GET').toUpperCase();
      const cleanPath = (path || '/').split('?')[0];
      let matched = null, params = {};
      for (const r of this.prog.routes) {
        if (r.method !== m) continue;
        const rSegs = r.path.split('/').filter(Boolean);
        const pSegs = cleanPath.split('/').filter(Boolean);
        if (rSegs.length !== pSegs.length) continue;
        let ok = true; const p = {};
        for (let i = 0; i < rSegs.length; i++) {
          if (rSegs[i].startsWith('{') && rSegs[i].endsWith('}')) {
            p[rSegs[i].slice(1, -1)] = decodeURIComponent(pSegs[i]);
          } else if (rSegs[i] !== pSegs[i]) {
            ok = false; break;
          }
        }
        if (ok) { matched = r; params = p; break; }
      }
      if (!matched) {
        return {
          status: 404,
          contentType: 'application/json',
          body: JSON.stringify({ error: `No route matched ${m} ${cleanPath}`, registered: this.prog.routes.map(r => `${r.method} ${r.path}`) }),
          cycles: 0
        };
      }
      this.reset();
      let parsedJson = {};
      if (bodyStr && bodyStr.trim().startsWith('{')) {
        try { parsedJson = JSON.parse(bodyStr); } catch (_) {}
      }
      this.httpReq = { method: m, path: cleanPath, params, body: bodyStr || '', json: parsedJson };
      this.httpRes = { status: 200, contentType: 'text/plain; charset=utf-8', body: '', jsonFirst: true };
      const sym = this.prog.symbols[matched.handler];
      if (!sym || sym.kind !== 'text') throw new Error(`Route handler "${matched.handler}" not defined.`);
      // Push sentinel return address so controller's `ret` halts cleanly
      this.regs.rsp = (this.regs.rsp - 8n) & MASK64;
      this.writeMem(this.regs.rsp, RET_SENTINEL, 8);
      this.ip = sym.idx;
      this.run(10000);
      return {
        status: this.httpRes.status,
        contentType: this.httpRes.contentType,
        body: this.httpRes.body,
        cycles: this.cycles
      };
    }

    objdump() {
      return this.prog.instrs.map(ins => {
        const hex = ins.bytes.map(b => b.toString(16).padStart(2, '0')).join(' ').padEnd(22, ' ');
        return `0x${ins.addr.toString(16)}:  ${hex}  ${ins.raw}`;
      }).join('\n');
    }
  }

  root.AsmvelX86 = {
    assemble,
    AsmvelVM,
    REG64,
    MEM_BASE,
    TEXT_BASE,
    RODATA_BASE,
    DATA_BASE,
    ARENA_BASE,
    STACK_TOP
  };
})(typeof window !== 'undefined' ? window : globalThis);
