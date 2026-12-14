/* ============================================================================
 *  Asmvel Standalone x86-64 Assembly -> WebAssembly 1.0 Compiler & Linux Runtime
 *  Zero dependencies · Runs in Browser, Node.js, Bun & Deno
 *
 *  Compiles arbitrary Intel-syntax x86-64 assembly (.text/.rodata/.data/.bss,
 *  all 16 GPRs + 32/16/8-bit sub-registers, memory addressing, loops, call/ret,
 *  stack, and Linux x86-64 syscalls) directly into a spec-compliant standalone
 *  WebAssembly 1.0 binary (.wasm) verified by WebAssembly.validate() and
 *  executed natively by the browser's Wasm JIT engine.
 * ============================================================================ */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Asm2Wasm = factory();
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const REG64 = ['rax','rcx','rdx','rbx','rsp','rbp','rsi','rdi','r8','r9','r10','r11','r12','r13','r14','r15'];
  const REG32 = ['eax','ecx','edx','ebx','esp','ebp','esi','edi','r8d','r9d','r10d','r11d','r12d','r13d','r14d','r15d'];
  const REG16 = ['ax','cx','dx','bx','sp','bp','si','di','r8w','r9w','r10w','r11w','r12w','r13w','r14w','r15w'];
  const REG8L = ['al','cl','dl','bl','spl','bpl','sil','dil','r8b','r9b','r10b','r11b','r12b','r13b','r14b','r15b'];
  const REG8H = { ah: 0, ch: 1, dh: 2, bh: 3 };

  const MEM_DATA_BASE = 0x1000;
  const MEM_HEAP_BASE = 0x6000;
  const MEM_STACK_TOP = 0xFF00;

  function parseReg(tok) {
    if (!tok) return null;
    const s = tok.trim().toLowerCase().replace(/^%/, '');
    let idx = REG64.indexOf(s);
    if (idx >= 0) return { idx, bits: 64, high: false, name: s };
    idx = REG32.indexOf(s);
    if (idx >= 0) return { idx, bits: 32, high: false, name: s };
    idx = REG16.indexOf(s);
    if (idx >= 0) return { idx, bits: 16, high: false, name: s };
    idx = REG8L.indexOf(s);
    if (idx >= 0) return { idx, bits: 8, high: false, name: s };
    if (Object.prototype.hasOwnProperty.call(REG8H, s)) return { idx: REG8H[s], bits: 8, high: true, name: s };
    return null;
  }

  function unescapeStr(raw) {
    const out = [];
    for (let i = 0; i < raw.length; i++) {
      const ch = raw[i];
      if (ch === '\\' && i + 1 < raw.length) {
        const n = raw[++i];
        if (n === 'n') out.push(10);
        else if (n === 'r') out.push(13);
        else if (n === 't') out.push(9);
        else if (n === '0') out.push(0);
        else if (n === '\\') out.push(92);
        else if (n === '"') out.push(34);
        else if (n === "'") out.push(39);
        else if (n === 'x' && i + 2 < raw.length) {
          out.push(parseInt(raw.slice(i + 1, i + 3), 16) & 0xff);
          i += 2;
        } else out.push(n.charCodeAt(0) & 0xff);
      } else {
        const enc = new TextEncoder().encode(ch);
        for (const b of enc) out.push(b);
      }
    }
    return out;
  }

  function splitArgs(s) {
    const out = [];
    let cur = '', inQ = null, depth = 0;
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if (inQ) {
        cur += c;
        if (c === '\\' && i + 1 < s.length) cur += s[++i];
        else if (c === inQ) inQ = null;
      } else {
        if (c === '"' || c === "'") { inQ = c; cur += c; }
        else if (c === '[') { depth++; cur += c; }
        else if (c === ']') { depth = Math.max(0, depth - 1); cur += c; }
        else if (c === ',' && depth === 0) { out.push(cur.trim()); cur = ''; }
        else cur += c;
      }
    }
    if (cur.trim()) out.push(cur.trim());
    return out;
  }

  function stripComment(line) {
    let inQ = null;
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (inQ) {
        if (c === '\\') { i++; continue; }
        if (c === inQ) inQ = null;
      } else {
        if (c === '"' || c === "'") inQ = c;
        else if (c === '#' || c === ';') return line.slice(0, i);
        else if (c === '/' && line[i + 1] === '/') return line.slice(0, i);
      }
    }
    return line;
  }

  function parseIntLit(s, consts, labels) {
    if (s == null) return null;
    const t = s.trim();
    if (!t) return null;
    if (/^'(?:\\.|[^'\\])'$/.test(t)) {
      const bytes = unescapeStr(t.slice(1, -1));
      return BigInt(bytes[0] || 0);
    }
    if (/^[+-]?0x[0-9a-f]+$/i.test(t)) return BigInt(t);
    if (/^[+-]?0b[01]+$/i.test(t)) return BigInt(t);
    if (/^[+-]?\d+$/.test(t)) return BigInt(t);
    if (consts && Object.prototype.hasOwnProperty.call(consts, t)) return BigInt(consts[t]);
    if (labels && Object.prototype.hasOwnProperty.call(labels, t)) return BigInt(labels[t]);
    return null;
  }

  function evalExpr(expr, consts, labels, curDataPos) {
    let s = expr.trim().replace(/\$/g, String(curDataPos || 0));
    const single = parseIntLit(s, consts, labels);
    if (single !== null) return single;
    // Simple additive/subtractive expression (e.g., msg_end - msg, label + 8)
    const tokens = s.match(/[+-]|[^+-\s]+/g);
    if (!tokens) return null;
    let acc = 0n, sign = 1n;
    for (const tk of tokens) {
      if (tk === '+') { sign = 1n; continue; }
      if (tk === '-') { sign = -1n; continue; }
      const v = parseIntLit(tk, consts, labels);
      if (v === null) return null;
      acc += sign * v;
      sign = 1n;
    }
    return acc;
  }

  function parseOperand(raw, consts, dataLabels, codeLabels) {
    const s = raw.trim();
    const reg = parseReg(s);
    if (reg) return { kind: 'reg', reg };

    // Memory operand: optional size prefix + [ ... ]
    let sizeBits = 64;
    let inner = s;
    const sizeMatch = /^(byte|word|dword|qword)\s+(?:ptr\s+)?(\[.*\])$/i.exec(s);
    if (sizeMatch) {
      const sz = sizeMatch[1].toLowerCase();
      sizeBits = sz === 'byte' ? 8 : sz === 'word' ? 16 : sz === 'dword' ? 32 : 64;
      inner = sizeMatch[2];
    }
    if (inner.startsWith('[') && inner.endsWith(']')) {
      const body = inner.slice(1, -1).trim();
      const parts = body.match(/[+-]|[^+-\s]+/g) || [];
      let base = null, index = null, scale = 1, disp = 0n, sign = 1;
      for (const p of parts) {
        if (p === '+') { sign = 1; continue; }
        if (p === '-') { sign = -1; continue; }
        if (p.toLowerCase() === 'rip') continue; // RIP-relative becomes direct label address
        if (p.includes('*')) {
          const [a, b] = p.split('*').map(x => x.trim());
          const ra = parseReg(a), rb = parseReg(b);
          if (ra) { index = ra.idx; scale = parseInt(b, 10) || 1; }
          else if (rb) { index = rb.idx; scale = parseInt(a, 10) || 1; }
          continue;
        }
        const r = parseReg(p);
        if (r) {
          if (base === null && sign === 1) base = r.idx;
          else if (index === null) { index = r.idx; scale = sign; }
          continue;
        }
        const v = parseIntLit(p, consts, dataLabels);
        if (v !== null) disp += BigInt(sign) * v;
      }
      return { kind: 'mem', sizeBits, base, index, scale, disp };
    }

    // Immediate or symbol (offset label)
    const clean = s.replace(/^offset\s+/i, '');
    if (codeLabels && Object.prototype.hasOwnProperty.call(codeLabels, clean)) {
      return { kind: 'label', name: clean, target: codeLabels[clean] };
    }
    const v = evalExpr(clean, consts, dataLabels, 0);
    if (v !== null) return { kind: 'imm', val: v };
    return { kind: 'sym', name: clean };
  }

  /* ==========================================================================
   *  LEB128 & WebAssembly 1.0 Binary Encoder
   * ========================================================================== */
  function uleb(v) {
    const out = [];
    let n = v >>> 0;
    do {
      let b = n & 0x7f;
      n >>>= 7;
      if (n !== 0) b |= 0x80;
      out.push(b);
    } while (n !== 0);
    return out;
  }

  function sleb64(val) {
    let n = BigInt.asIntN(64, BigInt(val));
    const out = [];
    while (true) {
      const b = Number(n & 0x7fn);
      n >>= 7n;
      const done = (n === 0n && (b & 0x40) === 0) || (n === -1n && (b & 0x40) !== 0);
      out.push(done ? b : (b | 0x80));
      if (done) break;
    }
    return out;
  }

  function sleb32(v) {
    let n = v | 0;
    const out = [];
    while (true) {
      const b = n & 0x7f;
      n >>= 7;
      const done = (n === 0 && (b & 0x40) === 0) || (n === -1 && (b & 0x40) !== 0);
      out.push(done ? b : (b | 0x80));
      if (done) break;
    }
    return out;
  }

  function strBytes(s) {
    const b = Array.from(new TextEncoder().encode(s));
    return [...uleb(b.length), ...b];
  }

  function section(id, payload) {
    return [id, ...uleb(payload.length), ...payload];
  }

  // Wasm opcodes
  const OP = {
    UNREACHABLE: 0x00, NOP: 0x01, BLOCK: 0x02, LOOP: 0x03, IF: 0x04, ELSE: 0x05,
    END: 0x0b, BR: 0x0c, BR_IF: 0x0d, BR_TABLE: 0x0e, RETURN: 0x0f, CALL: 0x10, DROP: 0x1a,
    LOCAL_GET: 0x20, LOCAL_SET: 0x21, LOCAL_TEE: 0x22,
    GLOBAL_GET: 0x23, GLOBAL_SET: 0x24,
    I64_LOAD: 0x29, I64_LOAD8_U: 0x31, I64_LOAD8_S: 0x30,
    I64_LOAD16_U: 0x33, I64_LOAD16_S: 0x32, I64_LOAD32_U: 0x35, I64_LOAD32_S: 0x34,
    I64_STORE: 0x37, I64_STORE8: 0x3c, I64_STORE16: 0x3d, I64_STORE32: 0x3e,
    I32_CONST: 0x41, I64_CONST: 0x42,
    I32_EQZ: 0x45, I32_EQ: 0x46, I32_LT_S: 0x48, I32_GE_S: 0x4e,
    I64_EQZ: 0x50, I64_EQ: 0x51, I64_NE: 0x52, I64_LT_S: 0x53, I64_LT_U: 0x54,
    I64_GT_S: 0x55, I64_GT_U: 0x56, I64_LE_S: 0x57, I64_LE_U: 0x58, I64_GE_S: 0x59, I64_GE_U: 0x5a,
    I32_ADD: 0x6a, I32_SUB: 0x6b,
    I64_ADD: 0x7c, I64_SUB: 0x7d, I64_MUL: 0x7e, I64_DIV_S: 0x7f, I64_DIV_U: 0x80,
    I64_REM_S: 0x81, I64_REM_U: 0x82, I64_AND: 0x83, I64_OR: 0x84, I64_XOR: 0x85,
    I64_SHL: 0x86, I64_SHR_S: 0x87, I64_SHR_U: 0x88, I64_ROTL: 0x89, I64_ROTR: 0x8a,
    I32_WRAP_I64: 0xa7, I64_EXTEND_I32_U: 0xad,
    I64_EXTEND8_S: 0xc2, I64_EXTEND16_S: 0xc3, I64_EXTEND32_S: 0xc4
  };

  /* ==========================================================================
   *  Assembler Front-End + True WebAssembly 1.0 Codegen
   *  Globals layout in generated Wasm module:
   *    g0..g15 : 16 mutable i64 CPU registers (rax..r15)
   *    g16     : i64 flags_a (last cmp/test lhs)
   *    g17     : i64 flags_b (last cmp/test rhs)
   *    g18     : i32 flags_op (0=cmp, 1=test)
   *    g19     : i32 halted (0=running, 1=exited)
   *    g20     : i64 exit_code
   *    g21     : i32 steps_executed
   *  Memory: 2 pages (128 KiB linear RAM) exported as "memory"
   *  Import: env.syscall(num:i64, a1:i64, a2:i64, a3:i64, a4:i64, a5:i64, a6:i64) -> i64
   *  Export: _start() -> i64 (runs compiled x86-64 code natively in Wasm JIT!)
   *          get_reg(idx:i32) -> i64, get_steps() -> i32
   * ========================================================================== */
  function compile(source) {
    const errors = [];
    const lines = String(source || '').split(/\r?\n/);
    const consts = {};
    const dataLabels = {};
    const codeLabels = {};
    const dataBytes = [];
    let sectionName = '.text';
    let entryLabel = null;
    const rawInstrs = [];

    function curDataAddr() { return MEM_DATA_BASE + dataBytes.length; }

    function pushDataInt(val, bytes) {
      let v = BigInt.asUintN(64, BigInt(val));
      for (let i = 0; i < bytes; i++) {
        dataBytes.push(Number((v >> BigInt(i * 8)) & 0xffn));
      }
    }

    // Pass 1: parse directives, sections, data bytes, constants, labels, instructions
    for (let ln = 0; ln < lines.length; ln++) {
      let line = stripComment(lines[ln]).trim();
      if (!line) continue;

      // Ignore GAS syntax directives we handle automatically
      if (/^\.(intel_syntax|att_syntax|syntax|arch|file|ident|type|size|cfi_|p2align|balign|align|include)/i.test(line)) {
        if (/^\.(balign|align)/i.test(line) && sectionName !== '.text') {
          const al = parseInt(line.split(/\s+/)[1], 10) || 8;
          while (dataBytes.length % al !== 0) dataBytes.push(0);
        }
        continue;
      }

      // Section switches
      if (/^\.(text|data|rodata|bss)\b/i.test(line) || /^section\s+\.(text|data|rodata|bss)\b/i.test(line) || /^\.section\s+\.(text|data|rodata|bss)\b/i.test(line)) {
        const m = /\.(text|data|rodata|bss)/i.exec(line);
        sectionName = '.' + m[1].toLowerCase();
        continue;
      }

      // .global / .globl / global
      const globM = /^\.?globa?l\s+([A-Za-z_.$][\w.$]*)/i.exec(line);
      if (globM) {
        if (!entryLabel || globM[1] === '_start' || globM[1] === 'main') entryLabel = globM[1];
        continue;
      }

      // .equ NAME, EXPR  or  NAME equ EXPR
      const equ1 = /^\.(?:equ|set)\s+([A-Za-z_.$][\w.$]*)\s*,\s*(.+)$/i.exec(line);
      if (equ1) {
        const v = evalExpr(equ1[2], consts, dataLabels, curDataAddr());
        consts[equ1[1]] = v !== null ? v : 0n;
        continue;
      }
      const equ2 = /^([A-Za-z_.$][\w.$]*)\s+equ\s+(.+)$/i.exec(line);
      if (equ2) {
        const v = evalExpr(equ2[2], consts, dataLabels, curDataAddr());
        consts[equ2[1]] = v !== null ? v : 0n;
        continue;
      }

      // Leading label(s): foo:
      while (true) {
        const lm = /^([A-Za-z_.$][\w.$]*|\d+):(.*)$/.exec(line);
        if (!lm) break;
        const name = lm[1];
        if (sectionName === '.text') {
          codeLabels[name] = rawInstrs.length;
        } else {
          dataLabels[name] = curDataAddr();
        }
        line = lm[2].trim();
        if (!line) break;
      }
      if (!line) continue;

      // Data directives (both GAS and NASM styles!)
      if (sectionName !== '.text' || /^\.(ascii|asciz|string|byte|word|long|int|quad|space|skip|zero)\b/i.test(line) || /^[A-Za-z_.$][\w.$]*\s+(db|dw|dd|dq|resb|resw|resd|resq)\b/i.test(line)) {
        const nasmLbl = /^([A-Za-z_.$][\w.$]*)\s+(db|dw|dd|dq|resb|resw|resd|resq)\s+(.+)$/i.exec(line);
        let dir, rest;
        if (nasmLbl) {
          dataLabels[nasmLbl[1]] = curDataAddr();
          dir = nasmLbl[2].toLowerCase();
          rest = nasmLbl[3];
        } else {
          const dm = /^\.?([a-z]+)\s*(.*)$/i.exec(line);
          dir = dm ? dm[1].toLowerCase() : '';
          rest = dm ? dm[2] : '';
        }

        if (dir === 'ascii' || dir === 'asciz' || dir === 'string') {
          const args = splitArgs(rest);
          for (const a of args) {
            const q = /^"(.*)"$/.exec(a) || /^'(.*)'$/.exec(a);
            if (q) {
              for (const b of unescapeStr(q[1])) dataBytes.push(b);
              if (dir === 'asciz' || dir === 'string') dataBytes.push(0);
            }
          }
          continue;
        }
        if (dir === 'db' || dir === 'byte') {
          for (const a of splitArgs(rest)) {
            const q = /^"(.*)"$/.exec(a) || /^'(.*)'$/.exec(a);
            if (q && (a[0] === '"' || q[1].length > 1)) {
              for (const b of unescapeStr(q[1])) dataBytes.push(b);
            } else {
              const v = evalExpr(a, consts, dataLabels, curDataAddr());
              pushDataInt(v !== null ? v : 0n, 1);
            }
          }
          continue;
        }
        if (dir === 'dw' || dir === 'word') {
          for (const a of splitArgs(rest)) pushDataInt(evalExpr(a, consts, dataLabels, curDataAddr()) || 0n, 2);
          continue;
        }
        if (dir === 'dd' || dir === 'long' || dir === 'int') {
          for (const a of splitArgs(rest)) pushDataInt(evalExpr(a, consts, dataLabels, curDataAddr()) || 0n, 4);
          continue;
        }
        if (dir === 'dq' || dir === 'quad') {
          for (const a of splitArgs(rest)) pushDataInt(evalExpr(a, consts, dataLabels, curDataAddr()) || 0n, 8);
          continue;
        }
        if (dir === 'space' || dir === 'skip' || dir === 'zero' || dir === 'resb' || dir === 'resw' || dir === 'resd' || dir === 'resq') {
          const mult = dir === 'resw' ? 2 : dir === 'resd' ? 4 : dir === 'resq' ? 8 : 1;
          const parts = splitArgs(rest);
          const count = Number(evalExpr(parts[0] || '0', consts, dataLabels, curDataAddr()) || 0n) * mult;
          const fill = Number(evalExpr(parts[1] || '0', consts, dataLabels, curDataAddr()) || 0n) & 0xff;
          for (let i = 0; i < Math.min(count, 32768); i++) dataBytes.push(fill);
          continue;
        }
      }

      // Instruction in .text
      const im = /^([A-Za-z][A-Za-z0-9_]*)\s*(.*)$/.exec(line);
      if (!im) {
        errors.push(`Line ${ln + 1}: cannot parse "${line}"`);
        continue;
      }
      const op = im[1].toLowerCase();
      const args = im[2] ? splitArgs(im[2]) : [];
      rawInstrs.push({ line: ln + 1, op, rawArgs: args, text: line });
    }

    if (rawInstrs.length === 0) {
      errors.push('No instructions found in .text section.');
      return { ok: false, errors, wasmBytes: new Uint8Array(0), wat: '', labels: codeLabels, dataLabels };
    }

    // Resolve operands in Pass 2
    const instrs = rawInstrs.map(ins => ({
      ...ins,
      args: ins.rawArgs.map(a => parseOperand(a, consts, dataLabels, codeLabels))
    }));

    const startPC = (entryLabel && Object.prototype.hasOwnProperty.call(codeLabels, entryLabel))
      ? codeLabels[entryLabel]
      : (Object.prototype.hasOwnProperty.call(codeLabels, '_start') ? codeLabels._start
        : (Object.prototype.hasOwnProperty.call(codeLabels, 'main') ? codeLabels.main : 0));

    // Helper emitters for Wasm function body
    // Locals in _start:
    //   l0: i32 pc
    //   l1: i64 tmp0
    //   l2: i64 tmp1
    //   l3: i32 addr
    const L_PC = 0, L_T0 = 1, L_T1 = 2, L_ADDR = 3;
    const G_FA = 16, G_FB = 17, G_FOP = 18, G_HALT = 19, G_EXIT = 20, G_STEPS = 21;

    function emitAddr(opnd, code) {
      if (opnd.base !== null) {
        code.push(OP.GLOBAL_GET, ...uleb(opnd.base), OP.I32_WRAP_I64);
      } else {
        code.push(OP.I32_CONST, ...sleb32(0));
      }
      if (opnd.index !== null) {
        code.push(OP.GLOBAL_GET, ...uleb(opnd.index), OP.I32_WRAP_I64);
        if (opnd.scale !== 1) {
          code.push(OP.I32_CONST, ...sleb32(opnd.scale), 0x6c); // i32.mul
        }
        code.push(OP.I32_ADD);
      }
      if (opnd.disp !== 0n) {
        code.push(OP.I32_CONST, ...sleb32(Number(opnd.disp & 0xffffffffn)), OP.I32_ADD);
      }
      // Keep inside 128 KiB Wasm memory safely (mask 0x1FFFF)
      code.push(OP.I32_CONST, ...sleb32(0x1FFFF), 0x71); // i32.and
    }

    function emitReadOp(opnd, code, signed) {
      if (opnd.kind === 'imm') {
        code.push(OP.I64_CONST, ...sleb64(opnd.val));
        return;
      }
      if (opnd.kind === 'label') {
        code.push(OP.I64_CONST, ...sleb64(BigInt(opnd.target)));
        return;
      }
      if (opnd.kind === 'reg') {
        code.push(OP.GLOBAL_GET, ...uleb(opnd.reg.idx));
        if (opnd.reg.high) {
          code.push(OP.I64_CONST, ...sleb64(8n), OP.I64_SHR_U, OP.I64_CONST, ...sleb64(0xffn), OP.I64_AND);
        } else if (opnd.reg.bits === 32) {
          code.push(OP.I64_CONST, ...sleb64(0xffffffffn), OP.I64_AND);
          if (signed) code.push(OP.I64_EXTEND32_S);
        } else if (opnd.reg.bits === 16) {
          code.push(OP.I64_CONST, ...sleb64(0xffffn), OP.I64_AND);
          if (signed) code.push(OP.I64_EXTEND16_S);
        } else if (opnd.reg.bits === 8) {
          code.push(OP.I64_CONST, ...sleb64(0xffn), OP.I64_AND);
          if (signed) code.push(OP.I64_EXTEND8_S);
        }
        return;
      }
      if (opnd.kind === 'mem') {
        emitAddr(opnd, code);
        if (opnd.sizeBits === 8) code.push(signed ? OP.I64_LOAD8_S : OP.I64_LOAD8_U, 0, 0);
        else if (opnd.sizeBits === 16) code.push(signed ? OP.I64_LOAD16_S : OP.I64_LOAD16_U, 0, 0);
        else if (opnd.sizeBits === 32) code.push(signed ? OP.I64_LOAD32_S : OP.I64_LOAD32_U, 0, 0);
        else code.push(OP.I64_LOAD, 0, 0);
        return;
      }
      code.push(OP.I64_CONST, ...sleb64(0n));
    }

    // Assumes i64 value to write is on top of Wasm stack
    function emitWriteOp(opnd, code) {
      if (opnd.kind === 'reg') {
        const r = opnd.reg;
        if (r.bits === 64) {
          code.push(OP.GLOBAL_SET, ...uleb(r.idx));
        } else if (r.bits === 32) {
          // x86-64 rule: writing 32-bit register zero-extends upper 32 bits!
          code.push(OP.I64_CONST, ...sleb64(0xffffffffn), OP.I64_AND, OP.GLOBAL_SET, ...uleb(r.idx));
        } else if (r.bits === 16) {
          code.push(OP.I64_CONST, ...sleb64(0xffffn), OP.I64_AND, OP.LOCAL_SET, ...uleb(L_T1));
          code.push(OP.GLOBAL_GET, ...uleb(r.idx), OP.I64_CONST, ...sleb64(~0xffffn), OP.I64_AND, OP.LOCAL_GET, ...uleb(L_T1), OP.I64_OR, OP.GLOBAL_SET, ...uleb(r.idx));
        } else if (r.high) {
          code.push(OP.I64_CONST, ...sleb64(0xffn), OP.I64_AND, OP.I64_CONST, ...sleb64(8n), OP.I64_SHL, OP.LOCAL_SET, ...uleb(L_T1));
          code.push(OP.GLOBAL_GET, ...uleb(r.idx), OP.I64_CONST, ...sleb64(~0xff00n), OP.I64_AND, OP.LOCAL_GET, ...uleb(L_T1), OP.I64_OR, OP.GLOBAL_SET, ...uleb(r.idx));
        } else {
          code.push(OP.I64_CONST, ...sleb64(0xffn), OP.I64_AND, OP.LOCAL_SET, ...uleb(L_T1));
          code.push(OP.GLOBAL_GET, ...uleb(r.idx), OP.I64_CONST, ...sleb64(~0xffn), OP.I64_AND, OP.LOCAL_GET, ...uleb(L_T1), OP.I64_OR, OP.GLOBAL_SET, ...uleb(r.idx));
        }
        return;
      }
      if (opnd.kind === 'mem') {
        code.push(OP.LOCAL_SET, ...uleb(L_T1));
        emitAddr(opnd, code);
        code.push(OP.LOCAL_GET, ...uleb(L_T1));
        if (opnd.sizeBits === 8) code.push(OP.I64_STORE8, 0, 0);
        else if (opnd.sizeBits === 16) code.push(OP.I64_STORE16, 0, 0);
        else if (opnd.sizeBits === 32) code.push(OP.I64_STORE32, 0, 0);
        else code.push(OP.I64_STORE, 0, 0);
        return;
      }
      code.push(OP.DROP);
    }

    function emitSetFlagsCmp(code) {
      // expects tmp0 = lhs, tmp1 = rhs already set
      code.push(OP.LOCAL_GET, ...uleb(L_T0), OP.GLOBAL_SET, ...uleb(G_FA));
      code.push(OP.LOCAL_GET, ...uleb(L_T1), OP.GLOBAL_SET, ...uleb(G_FB));
      code.push(OP.I32_CONST, 0, OP.GLOBAL_SET, ...uleb(G_FOP));
    }

    function emitSetFlagsResult(code) {
      // top of stack is duplicated into L_T0 -> flags_a = val, flags_b = 0, flags_op = 0 (val vs 0)
      code.push(OP.LOCAL_TEE, ...uleb(L_T0));
      code.push(OP.GLOBAL_SET, ...uleb(G_FA));
      code.push(OP.I64_CONST, 0, OP.GLOBAL_SET, ...uleb(G_FB));
      code.push(OP.I32_CONST, 0, OP.GLOBAL_SET, ...uleb(G_FOP));
      code.push(OP.LOCAL_GET, ...uleb(L_T0));
    }

    function emitCond(cc, code) {
      // Leaves i32 (0 or 1) on stack based on G_FA, G_FB, G_FOP
      // If G_FOP == 1 (test): compare (FA & FB) vs 0
      code.push(OP.GLOBAL_GET, ...uleb(G_FOP), OP.IF, 0x7e); // -> i64 effective lhs
      code.push(OP.GLOBAL_GET, ...uleb(G_FA), OP.GLOBAL_GET, ...uleb(G_FB), OP.I64_AND);
      code.push(OP.ELSE, OP.GLOBAL_GET, ...uleb(G_FA), OP.END, OP.LOCAL_SET, ...uleb(L_T0));
      code.push(OP.GLOBAL_GET, ...uleb(G_FOP), OP.IF, 0x7e, OP.I64_CONST, 0, OP.ELSE, OP.GLOBAL_GET, ...uleb(G_FB), OP.END, OP.LOCAL_SET, ...uleb(L_T1));

      code.push(OP.LOCAL_GET, ...uleb(L_T0), OP.LOCAL_GET, ...uleb(L_T1));
      switch (cc) {
        case 'je': case 'jz': code.push(OP.I64_EQ); break;
        case 'jne': case 'jnz': code.push(OP.I64_NE); break;
        case 'jl': case 'jnge': code.push(OP.I64_LT_S); break;
        case 'jle': case 'jng': code.push(OP.I64_LE_S); break;
        case 'jg': case 'jnle': code.push(OP.I64_GT_S); break;
        case 'jge': case 'jnl': code.push(OP.I64_GE_S); break;
        case 'jb': case 'jc': case 'jnae': code.push(OP.I64_LT_U); break;
        case 'jbe': case 'jna': code.push(OP.I64_LE_U); break;
        case 'ja': case 'jnbe': code.push(OP.I64_GT_U); break;
        case 'jae': case 'jnc': case 'jnb': code.push(OP.I64_GE_U); break;
        case 'js':
          code.push(OP.I64_SUB, OP.I64_CONST, 0, OP.I64_LT_S); break;
        case 'jns':
          code.push(OP.I64_SUB, OP.I64_CONST, 0, OP.I64_GE_S); break;
        default:
          code.push(OP.DROP, OP.DROP, OP.I32_CONST, 0);
      }
    }

    function emitPushVal(code) {
      // value i64 on stack -> rsp -= 8; [rsp] = val
      code.push(OP.LOCAL_SET, ...uleb(L_T1));
      code.push(OP.GLOBAL_GET, 4, OP.I64_CONST, ...sleb64(8n), OP.I64_SUB, OP.GLOBAL_SET, 4);
      code.push(OP.GLOBAL_GET, 4, OP.I32_WRAP_I64, OP.I32_CONST, ...sleb32(0x1FFFF), 0x71);
      code.push(OP.LOCAL_GET, ...uleb(L_T1), OP.I64_STORE, 0, 0);
    }

    function emitPopVal(code) {
      // -> leaves i64 on stack; rsp += 8
      code.push(OP.GLOBAL_GET, 4, OP.I32_WRAP_I64, OP.I32_CONST, ...sleb32(0x1FFFF), 0x71, OP.I64_LOAD, 0, 0);
      code.push(OP.GLOBAL_GET, 4, OP.I64_CONST, ...sleb64(8n), OP.I64_ADD, OP.GLOBAL_SET, 4);
    }

    // Compile each instruction into a Wasm dispatch branch inside a single br_table loop!
    // Structure:
    //   block $done
    //     loop $tick
    //       if (halted || pc < 0 || pc >= N || steps >= maxSteps) br $done
    //       steps++
    //       block $b_{N-1}
    //         ...
    //           block $b_0
    //             block $dispatch
    //               local.get $pc
    //               br_table 0 1 ... N-1 (default -> $done)
    //             end
    //             <instr 0>  br $tick
    //           end
    //           <instr 1>    br $tick
    //         ...
    //       end
    //       br $tick
    //     end
    //   end
    const N = instrs.length;
    const body = [];
    // Locals: 1x i32 (pc), 2x i64 (t0, t1), 1x i32 (addr) -> 3 local decl groups
    body.push(...uleb(3));
    body.push(...uleb(1), 0x7f); // l0: i32
    body.push(...uleb(2), 0x7e); // l1, l2: i64
    body.push(...uleb(1), 0x7f); // l3: i32

    // Init rsp = MEM_STACK_TOP, rbp = MEM_STACK_TOP, pc = startPC
    body.push(OP.I64_CONST, ...sleb64(BigInt(MEM_STACK_TOP)), OP.GLOBAL_SET, 4);
    body.push(OP.I64_CONST, ...sleb64(BigInt(MEM_STACK_TOP)), OP.GLOBAL_SET, 5);
    body.push(OP.I32_CONST, ...sleb32(startPC), OP.LOCAL_SET, ...uleb(L_PC));

    body.push(OP.BLOCK, 0x40);   // $done (outermost)
    body.push(OP.LOOP, 0x40);    // $tick

    // Guard: halted != 0 || pc < 0 || pc >= N || steps >= 500000
    body.push(OP.GLOBAL_GET, ...uleb(G_HALT), OP.BR_IF, 1);
    body.push(OP.LOCAL_GET, ...uleb(L_PC), OP.I32_CONST, 0, OP.I32_LT_S, OP.BR_IF, 1);
    body.push(OP.LOCAL_GET, ...uleb(L_PC), OP.I32_CONST, ...sleb32(N), OP.I32_GE_S, OP.BR_IF, 1);
    body.push(OP.GLOBAL_GET, ...uleb(G_STEPS), OP.I32_CONST, ...sleb32(500000), OP.I32_GE_S, OP.BR_IF, 1);
    body.push(OP.GLOBAL_GET, ...uleb(G_STEPS), OP.I32_CONST, 1, OP.I32_ADD, OP.GLOBAL_SET, ...uleb(G_STEPS));

    // Open N + 1 nested blocks for br_table dispatch
    for (let i = 0; i <= N; i++) body.push(OP.BLOCK, 0x40);

    // Dispatch table
    body.push(OP.LOCAL_GET, ...uleb(L_PC));
    body.push(OP.BR_TABLE, ...uleb(N));
    for (let i = 0; i < N; i++) body.push(...uleb(i));
    body.push(...uleb(N + 2)); // default -> $done
    body.push(OP.END); // close $dispatch

    const watLines = [
      '(module',
      '  (import "env" "syscall" (func $syscall (param i64 i64 i64 i64 i64 i64 i64) (result i64)))',
      '  (memory (export "memory") 2)',
      `  ;; 16 x86-64 GPRs (rax..r15) + FLAGS + syscall bridge (${dataBytes.length}B static data, ${N} instructions)`
    ];

    for (let i = 0; i < N; i++) {
      const ins = instrs[i];
      const op = ins.op;
      const a0 = ins.args[0], a1 = ins.args[1], a2 = ins.args[2];
      const tickDepth = (N - i); // depth from inside case i to $tick loop!
      const doneDepth = tickDepth + 1;

      // Default next PC = i + 1 (overridden by jumps/calls/ret)
      const setNextPc = (target) => {
        body.push(OP.I32_CONST, ...sleb32(target), OP.LOCAL_SET, ...uleb(L_PC));
      };
      setNextPc(i + 1);

      watLines.push(`  ;; [${String(i).padStart(2,'0')}] ${ins.text}`);

      if (op === 'nop' || op === 'endbr64' || op === 'cld') {
        // no-op
      } else if (op === 'mov' || op === 'movabs') {
        emitReadOp(a1, body, false);
        emitWriteOp(a0, body);
      } else if (op === 'movzx' || op === 'movzb' || op === 'movzbq' || op === 'movzw' || op === 'movzwq') {
        emitReadOp(a1, body, false);
        emitWriteOp(a0, body);
      } else if (op === 'movsx' || op === 'movsxd' || op === 'movsbq' || op === 'movswq' || op === 'movslq') {
        emitReadOp(a1, body, true);
        emitWriteOp(a0, body);
      } else if (op === 'lea') {
        if (a1 && a1.kind === 'mem') {
          emitAddr(a1, body);
          body.push(OP.I64_EXTEND_I32_U);
        } else {
          emitReadOp(a1, body, false);
        }
        emitWriteOp(a0, body);
      } else if (op === 'xchg') {
        emitReadOp(a0, body, false);
        body.push(OP.LOCAL_SET, ...uleb(L_T0));
        emitReadOp(a1, body, false);
        emitWriteOp(a0, body);
        body.push(OP.LOCAL_GET, ...uleb(L_T0));
        emitWriteOp(a1, body);
      } else if (op === 'add' || op === 'sub' || op === 'and' || op === 'or' || op === 'xor') {
        const wop = op === 'add' ? OP.I64_ADD : op === 'sub' ? OP.I64_SUB : op === 'and' ? OP.I64_AND : op === 'or' ? OP.I64_OR : OP.I64_XOR;
        emitReadOp(a0, body, false);
        emitReadOp(a1, body, false);
        body.push(wop);
        emitSetFlagsResult(body);
        emitWriteOp(a0, body);
      } else if (op === 'inc' || op === 'dec') {
        emitReadOp(a0, body, false);
        body.push(OP.I64_CONST, 1, op === 'inc' ? OP.I64_ADD : OP.I64_SUB);
        emitSetFlagsResult(body);
        emitWriteOp(a0, body);
      } else if (op === 'neg') {
        body.push(OP.I64_CONST, 0);
        emitReadOp(a0, body, false);
        body.push(OP.I64_SUB);
        emitSetFlagsResult(body);
        emitWriteOp(a0, body);
      } else if (op === 'not') {
        emitReadOp(a0, body, false);
        body.push(OP.I64_CONST, ...sleb64(-1n), OP.I64_XOR);
        emitWriteOp(a0, body);
      } else if (op === 'shl' || op === 'sal' || op === 'shr' || op === 'sar' || op === 'rol' || op === 'ror') {
        const wop = (op === 'shl' || op === 'sal') ? OP.I64_SHL : op === 'shr' ? OP.I64_SHR_U : op === 'sar' ? OP.I64_SHR_S : op === 'rol' ? OP.I64_ROTL : OP.I64_ROTR;
        emitReadOp(a0, body, op === 'sar');
        emitReadOp(a1, body, false);
        body.push(wop);
        emitSetFlagsResult(body);
        emitWriteOp(a0, body);
      } else if (op === 'imul') {
        if (a2) {
          emitReadOp(a1, body, true);
          emitReadOp(a2, body, true);
          body.push(OP.I64_MUL);
          emitWriteOp(a0, body);
        } else if (a1) {
          emitReadOp(a0, body, true);
          emitReadOp(a1, body, true);
          body.push(OP.I64_MUL);
          emitWriteOp(a0, body);
        } else {
          body.push(OP.GLOBAL_GET, 0);
          emitReadOp(a0, body, true);
          body.push(OP.I64_MUL, OP.GLOBAL_SET, 0);
        }
      } else if (op === 'mul') {
        body.push(OP.GLOBAL_GET, 0);
        emitReadOp(a0, body, false);
        body.push(OP.I64_MUL, OP.GLOBAL_SET, 0);
        body.push(OP.I64_CONST, 0, OP.GLOBAL_SET, 2); // rdx = 0 (64-bit fast path)
      } else if (op === 'div' || op === 'idiv') {
        emitReadOp(a0, body, op === 'idiv');
        body.push(OP.LOCAL_TEE, ...uleb(L_T1));
        body.push(OP.I64_EQZ, OP.IF, 0x40, OP.I32_CONST, 1, OP.GLOBAL_SET, ...uleb(G_HALT), OP.ELSE);
        body.push(OP.GLOBAL_GET, 0, OP.LOCAL_GET, ...uleb(L_T1), op === 'idiv' ? OP.I64_DIV_S : OP.I64_DIV_U, OP.LOCAL_SET, ...uleb(L_T0));
        body.push(OP.GLOBAL_GET, 0, OP.LOCAL_GET, ...uleb(L_T1), op === 'idiv' ? OP.I64_REM_S : OP.I64_REM_U, OP.GLOBAL_SET, 2); // rdx = rem
        body.push(OP.LOCAL_GET, ...uleb(L_T0), OP.GLOBAL_SET, 0); // rax = quot
        body.push(OP.END);
      } else if (op === 'cqo' || op === 'cdq') {
        body.push(OP.GLOBAL_GET, 0, OP.I64_CONST, ...sleb64(63n), OP.I64_SHR_S, OP.GLOBAL_SET, 2);
      } else if (op === 'cmp') {
        emitReadOp(a0, body, false);
        body.push(OP.LOCAL_SET, ...uleb(L_T0));
        emitReadOp(a1, body, false);
        body.push(OP.LOCAL_SET, ...uleb(L_T1));
        emitSetFlagsCmp(body);
      } else if (op === 'test') {
        emitReadOp(a0, body, false);
        body.push(OP.GLOBAL_SET, ...uleb(G_FA));
        emitReadOp(a1, body, false);
        body.push(OP.GLOBAL_SET, ...uleb(G_FB));
        body.push(OP.I32_CONST, 1, OP.GLOBAL_SET, ...uleb(G_FOP));
      } else if (op === 'push') {
        emitReadOp(a0, body, false);
        emitPushVal(body);
      } else if (op === 'pop') {
        emitPopVal(body);
        emitWriteOp(a0, body);
      } else if (op === 'jmp') {
        if (a0 && a0.kind === 'label') {
          setNextPc(a0.target);
        } else if (a0) {
          emitReadOp(a0, body, false);
          body.push(OP.I32_WRAP_I64, OP.LOCAL_SET, ...uleb(L_PC));
        } else {
          errors.push(`Line ${ins.line}: unknown jump target`);
        }
      } else if (/^j(e|z|ne|nz|l|nge|le|ng|g|nle|ge|nl|b|c|nae|be|na|a|nbe|ae|nc|nb|s|ns)$/.test(op)) {
        if (a0 && a0.kind === 'label') {
          emitCond(op, body);
          body.push(OP.IF, 0x40);
          setNextPc(a0.target);
          body.push(OP.END);
        } else {
          errors.push(`Line ${ins.line}: unknown jump label "${ins.rawArgs[0] || ''}"`);
        }
      } else if (op === 'loop') {
        // rcx--; if (rcx != 0) jmp target
        body.push(OP.GLOBAL_GET, 1, OP.I64_CONST, 1, OP.I64_SUB, OP.GLOBAL_SET, 1);
        if (a0 && a0.kind === 'label') {
          body.push(OP.GLOBAL_GET, 1, OP.I64_CONST, 0, OP.I64_NE, OP.IF, 0x40);
          setNextPc(a0.target);
          body.push(OP.END);
        }
      } else if (op === 'call') {
        body.push(OP.I64_CONST, ...sleb64(BigInt(i + 1)));
        emitPushVal(body);
        if (a0 && a0.kind === 'label') {
          setNextPc(a0.target);
        } else if (a0) {
          emitReadOp(a0, body, false);
          body.push(OP.I32_WRAP_I64, OP.LOCAL_SET, ...uleb(L_PC));
        }
      } else if (op === 'ret') {
        // If rsp >= MEM_STACK_TOP, main/start returned cleanly -> halt with exit_code = rax!
        body.push(OP.GLOBAL_GET, 4, OP.I64_CONST, ...sleb64(BigInt(MEM_STACK_TOP)), OP.I64_GE_U, OP.IF, 0x40);
        body.push(OP.GLOBAL_GET, 0, OP.GLOBAL_SET, ...uleb(G_EXIT));
        body.push(OP.I32_CONST, 1, OP.GLOBAL_SET, ...uleb(G_HALT));
        body.push(OP.ELSE);
        emitPopVal(body);
        body.push(OP.I32_WRAP_I64, OP.LOCAL_SET, ...uleb(L_PC));
        body.push(OP.END);
      } else if (op === 'syscall' || op === 'int') {
        // Call imported env.syscall(rax, rdi, rsi, rdx, r10, r8, r9) -> rax
        body.push(OP.GLOBAL_GET, 0);  // rax = syscall num
        body.push(OP.GLOBAL_GET, 7);  // rdi = arg1
        body.push(OP.GLOBAL_GET, 6);  // rsi = arg2
        body.push(OP.GLOBAL_GET, 2);  // rdx = arg3
        body.push(OP.GLOBAL_GET, 10); // r10 = arg4
        body.push(OP.GLOBAL_GET, 8);  // r8  = arg5
        body.push(OP.GLOBAL_GET, 9);  // r9  = arg6
        body.push(OP.CALL, 0);
        body.push(OP.GLOBAL_SET, 0);
        // Check if SYS_exit (60) or SYS_exit_group (231) halted execution
        body.push(OP.GLOBAL_GET, 0, OP.I64_CONST, ...sleb64(-999999999n), OP.I64_EQ, OP.IF, 0x40);
        body.push(OP.GLOBAL_GET, 7, OP.GLOBAL_SET, ...uleb(G_EXIT));
        body.push(OP.I32_CONST, 1, OP.GLOBAL_SET, ...uleb(G_HALT));
        body.push(OP.END);
      } else if (op === 'hlt') {
        body.push(OP.I32_CONST, 1, OP.GLOBAL_SET, ...uleb(G_HALT));
      } else {
        errors.push(`Line ${ins.line}: unsupported instruction "${op}"`);
      }

      // Jump back to $tick loop
      body.push(OP.BR, ...uleb(tickDepth));
      body.push(OP.END); // close case block
    }

    body.push(OP.END); // close $tick loop
    body.push(OP.END); // close $done block
    body.push(OP.GLOBAL_GET, ...uleb(G_EXIT));
    body.push(OP.END); // end func _start

    watLines.push('  (func (export "_start") (result i64) ... )');
    watLines.push('  (func (export "get_reg") (param i32) (result i64) ... )');
    watLines.push('  (func (export "get_steps") (result i32) (global.get 21))');
    watLines.push(')');

    if (errors.length > 0) {
      return { ok: false, errors, wasmBytes: new Uint8Array(0), wat: watLines.join('\n'), labels: codeLabels, dataLabels };
    }

    // Build helper function get_reg(idx: i32) -> i64
    const getRegBody = [0]; // 0 locals
    for (let r = 0; r < 16; r++) {
      getRegBody.push(OP.LOCAL_GET, 0, OP.I32_CONST, ...sleb32(r), OP.I32_EQ, OP.IF, 0x40, OP.GLOBAL_GET, ...uleb(r), OP.RETURN, OP.END);
    }
    getRegBody.push(OP.I64_CONST, 0, OP.END);

    // Build helper function get_steps() -> i32
    const getStepsBody = [0, OP.GLOBAL_GET, ...uleb(G_STEPS), OP.END];

    // Assemble complete Wasm 1.0 binary!
    // Type section (id 1):
    //   t0: (i64 x 7) -> (i64)    [env.syscall]
    //   t1: () -> (i64)           [_start]
    //   t2: (i32) -> (i64)        [get_reg]
    //   t3: () -> (i32)           [get_steps]
    const typeSec = section(1, [
      ...uleb(4),
      0x60, ...uleb(7), 0x7e, 0x7e, 0x7e, 0x7e, 0x7e, 0x7e, 0x7e, ...uleb(1), 0x7e,
      0x60, 0, ...uleb(1), 0x7e,
      0x60, ...uleb(1), 0x7f, ...uleb(1), 0x7e,
      0x60, 0, ...uleb(1), 0x7f
    ]);

    // Import section (id 2): env.syscall -> func 0 (type 0)
    const importSec = section(2, [
      ...uleb(1),
      ...strBytes('env'), ...strBytes('syscall'), 0x00, 0x00
    ]);

    // Function section (id 3): func 1 (_start: t1), func 2 (get_reg: t2), func 3 (get_steps: t3)
    const funcSec = section(3, [...uleb(3), 1, 2, 3]);

    // Memory section (id 5): 2 pages = 128 KiB
    const memSec = section(5, [...uleb(1), 0x00, ...uleb(2)]);

    // Global section (id 6): 22 globals (g0..g17 i64, g18..g19 i32, g20 i64, g21 i32)
    const globalsPayload = [...uleb(22)];
    for (let g = 0; g < 18; g++) globalsPayload.push(0x7e, 0x01, OP.I64_CONST, 0, OP.END);
    globalsPayload.push(0x7f, 0x01, OP.I32_CONST, 0, OP.END); // g18 flags_op
    globalsPayload.push(0x7f, 0x01, OP.I32_CONST, 0, OP.END); // g19 halted
    globalsPayload.push(0x7e, 0x01, OP.I64_CONST, 0, OP.END); // g20 exit_code
    globalsPayload.push(0x7f, 0x01, OP.I32_CONST, 0, OP.END); // g21 steps
    const globalSec = section(6, globalsPayload);

    // Export section (id 7): memory, _start, get_reg, get_steps
    const exportSec = section(7, [
      ...uleb(4),
      ...strBytes('memory'), 0x02, 0,
      ...strBytes('_start'), 0x00, 1,
      ...strBytes('get_reg'), 0x00, 2,
      ...strBytes('get_steps'), 0x00, 3
    ]);

    // Code section (id 10)
    const codeSec = section(10, [
      ...uleb(3),
      ...uleb(body.length), ...body,
      ...uleb(getRegBody.length), ...getRegBody,
      ...uleb(getStepsBody.length), ...getStepsBody
    ]);

    // Data section (id 11): active segment at MEM_DATA_BASE
    const dataSec = dataBytes.length > 0 ? section(11, [
      ...uleb(1),
      0x00, OP.I32_CONST, ...sleb32(MEM_DATA_BASE), OP.END,
      ...uleb(dataBytes.length), ...dataBytes
    ]) : [];

    const wasm = new Uint8Array([
      0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
      ...typeSec, ...importSec, ...funcSec, ...memSec, ...globalSec, ...exportSec, ...codeSec, ...dataSec
    ]);

    return {
      ok: true,
      errors: [],
      wasmBytes: wasm,
      wat: watLines.join('\n'),
      labels: codeLabels,
      dataLabels,
      instrCount: N,
      dataSize: dataBytes.length
    };
  }

  /* ==========================================================================
   *  Virtual Linux x86-64 Kernel & Syscall Runner for Compiled .wasm Binaries
   * ========================================================================== */
  async function run(wasmBytes, opts) {
    const o = opts || {};
    const stdinBytes = new TextEncoder().encode(String(o.stdin || ''));
    let stdinPos = 0;
    let brkCur = MEM_HEAP_BASE;
    let stdout = '';
    let stderr = '';
    const decoder = new TextDecoder();
    const vfs = {
      '/etc/hostname': 'asmvel-wasm\n',
      '/proc/cpuinfo': 'processor\t: 0\nmodel name\t: Asmvel x86-64 -> WebAssembly 1.0 JIT\nflags\t\t: sse2 avx2 wasm1\n'
    };
    const fds = new Map();
    let nextFd = 3;
    let memory = null;

    const readCstr = (ptr) => {
      const mem = new Uint8Array(memory.buffer);
      let end = ptr;
      while (end < mem.length && mem[end] !== 0 && end - ptr < 4096) end++;
      return decoder.decode(mem.subarray(ptr, end));
    };

    const imports = {
      env: {
        syscall(num, a1, a2, a3, a4, a5, a6) {
          const n = Number(num);
          const mem = new Uint8Array(memory.buffer);
          const dv = new DataView(memory.buffer);

          if (n === 0) { // SYS_read(fd, buf, count)
            const fd = Number(a1), ptr = Number(a2) & 0x1FFFF, cnt = Math.min(Number(a3), 65536);
            if (fd === 0) {
              const avail = Math.min(cnt, stdinBytes.length - stdinPos);
              if (avail <= 0) return 0n;
              mem.set(stdinBytes.subarray(stdinPos, stdinPos + avail), ptr);
              stdinPos += avail;
              return BigInt(avail);
            }
            const f = fds.get(fd);
            if (!f) return -9n; // EBADF
            const avail = Math.min(cnt, f.data.length - f.pos);
            if (avail <= 0) return 0n;
            mem.set(f.data.subarray(f.pos, f.pos + avail), ptr);
            f.pos += avail;
            return BigInt(avail);
          }

          if (n === 1) { // SYS_write(fd, buf, count)
            const fd = Number(a1), ptr = Number(a2) & 0x1FFFF, cnt = Math.min(Math.max(0, Number(a3)), 65536);
            const slice = mem.subarray(ptr, Math.min(mem.length, ptr + cnt));
            const txt = decoder.decode(slice);
            if (fd === 1) { stdout += txt; if (o.onStdout) o.onStdout(txt); return BigInt(slice.length); }
            if (fd === 2) { stderr += txt; if (o.onStderr) o.onStderr(txt); return BigInt(slice.length); }
            return -9n;
          }

          if (n === 2 || n === 257) { // SYS_open / SYS_openat
            const pathPtr = Number(n === 2 ? a1 : a2) & 0x1FFFF;
            const path = readCstr(pathPtr);
            if (Object.prototype.hasOwnProperty.call(vfs, path)) {
              const fd = nextFd++;
              fds.set(fd, { data: new TextEncoder().encode(vfs[path]), pos: 0 });
              return BigInt(fd);
            }
            return -2n; // ENOENT
          }

          if (n === 3) { // SYS_close
            fds.delete(Number(a1));
            return 0n;
          }

          if (n === 12) { // SYS_brk(addr)
            const req = Number(a1);
            if (req === 0) return BigInt(brkCur);
            if (req >= MEM_HEAP_BASE && req < 0xE000) brkCur = req;
            return BigInt(brkCur);
          }

          if (n === 39) return 1337n; // SYS_getpid

          if (n === 60 || n === 231) { // SYS_exit / SYS_exit_group
            return -999999999n;
          }

          if (n === 63) { // SYS_uname(buf) — 6 fields x 65 bytes
            const p = Number(a1) & 0x1FFFF;
            const fields = ['Linux', 'asmvel-wasm', '6.12.0-asmvel', '#1 SMP WebAssembly 1.0 JIT', 'x86_64', '(none)'];
            fields.forEach((f, idx) => {
              const enc = new TextEncoder().encode(f);
              mem.fill(0, p + idx * 65, p + (idx + 1) * 65);
              mem.set(enc.subarray(0, 64), p + idx * 65);
            });
            return 0n;
          }

          if (n === 96) { // SYS_gettimeofday(tv, tz)
            const p = Number(a1) & 0x1FFFF;
            const ms = Date.now();
            dv.setBigInt64(p, BigInt(Math.floor(ms / 1000)), true);
            dv.setBigInt64(p + 8, BigInt((ms % 1000) * 1000), true);
            return 0n;
          }

          if (n === 228) { // SYS_clock_gettime(clk, tp)
            const p = Number(a2) & 0x1FFFF;
            const ms = Date.now();
            dv.setBigInt64(p, BigInt(Math.floor(ms / 1000)), true);
            dv.setBigInt64(p + 8, BigInt((ms % 1000) * 1000000), true);
            return 0n;
          }

          if (n === 318) { // SYS_getrandom(buf, len, flags)
            const p = Number(a1) & 0x1FFFF, cnt = Math.min(Number(a2), 1024);
            const slice = mem.subarray(p, p + cnt);
            if (typeof crypto !== 'undefined' && crypto.getRandomValues) crypto.getRandomValues(slice);
            else for (let i = 0; i < cnt; i++) slice[i] = (Math.random() * 256) | 0;
            return BigInt(cnt);
          }

          return -38n; // ENOSYS
        }
      }
    };

    const t0 = (typeof performance !== 'undefined' ? performance.now() : Date.now());
    const valid = WebAssembly.validate(wasmBytes);
    const { instance } = await WebAssembly.instantiate(wasmBytes, imports);
    memory = instance.exports.memory;
    const exitCode = Number(instance.exports._start());
    const elapsedMs = (typeof performance !== 'undefined' ? performance.now() : Date.now()) - t0;

    const regs = {};
    for (let i = 0; i < 16; i++) regs[REG64[i]] = instance.exports.get_reg(i);

    return {
      valid,
      exitCode,
      stdout,
      stderr,
      regs,
      steps: instance.exports.get_steps(),
      elapsedMs,
      memory: new Uint8Array(memory.buffer.slice(0))
    };
  }

  function exportStandaloneHtml(wasmBytes, title) {
    let b64 = '';
    for (let i = 0; i < wasmBytes.length; i++) b64 += String.fromCharCode(wasmBytes[i]);
    const encoded = typeof btoa === 'function' ? btoa(b64) : Buffer.from(wasmBytes).toString('base64');
    const safeTitle = String(title || 'Asmvel x86-64 -> WebAssembly Binary').replace(/</g, '&lt;');
    return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${safeTitle}</title>
<style>body{margin:0;padding:28px;background:#09090b;color:#fafafa;font:14px/1.6 ui-monospace,SFMono-Regular,Menlo,monospace}pre{background:#111114;border:1px solid #27272a;border-radius:10px;padding:18px;white-space:pre-wrap;color:#6ee7b7}.meta{color:#a1a1aa;font-size:12px;margin-bottom:12px}</style>
</head><body>
<h2 style="margin:0 0 6px">${safeTitle}</h2>
<div class="meta" id="meta">Compiled by Asmvel Assembly &rarr; WebAssembly 1.0 (${wasmBytes.length} bytes .wasm)</div>
<pre id="out">Running WebAssembly module...</pre>
<script>
(async()=>{
  const bin=Uint8Array.from(atob("${encoded}"),c=>c.charCodeAt(0));
  let mem,out="",brk=0x6000;const dec=new TextDecoder();
  const {instance}=await WebAssembly.instantiate(bin,{env:{syscall(n,a1,a2,a3){
    const m=new Uint8Array(mem.buffer),dv=new DataView(mem.buffer),k=Number(n);
    if(k===1){const s=dec.decode(m.subarray(Number(a2)&0x1ffff,(Number(a2)&0x1ffff)+Number(a3)));out+=s;return BigInt(s.length);}
    if(k===12){const r=Number(a1);if(!r)return BigInt(brk);if(r>=0x6000&&r<0xe000)brk=r;return BigInt(brk);}
    if(k===39)return 1337n;
    if(k===60||k===231)return -999999999n;
    if(k===63){const p=Number(a1)&0x1ffff;['Linux','asmvel-wasm','6.12.0','#1 Wasm JIT','x86_64',''].forEach((f,i)=>m.set(new TextEncoder().encode(f),p+i*65));return 0n;}
    if(k===228){const p=Number(a2)&0x1ffff,t=Date.now();dv.setBigInt64(p,BigInt(Math.floor(t/1000)),true);dv.setBigInt64(p+8,BigInt((t%1000)*1e6),true);return 0n;}
    if(k===318){const p=Number(a1)&0x1ffff,l=Math.min(Number(a2),1024);crypto.getRandomValues(m.subarray(p,p+l));return BigInt(l);}
    return -38n;
  }}});
  mem=instance.exports.memory;
  const code=Number(instance.exports._start());
  document.getElementById("out").textContent=out||"(no stdout)";
  document.getElementById("meta").textContent+=" · exit="+code+" · steps="+instance.exports.get_steps();
})();
</script></body></html>`;
  }

  return { compile, run, exportStandaloneHtml, REG64, MEM_DATA_BASE, MEM_HEAP_BASE, MEM_STACK_TOP };
});
