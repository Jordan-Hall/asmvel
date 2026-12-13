#!/usr/bin/env python3
"""Blade-to-x86-64 AOT template compiler for Asmvel (`artisan view:cache`)."""
import os
import re
import sys

_BLOCK_OPENERS = (
    "@if(", "@unless(", "@isset(", "@empty(", "@auth", "@guest",
    "@can(", "@cannot(", "@error(", "@foreach(", "@forelse(",
)
_BLOCK_CLOSERS = (
    "@endif", "@endunless", "@endisset", "@endempty", "@endauth", "@endguest",
    "@endcan", "@endcannot", "@enderror", "@endforeach", "@endforelse",
)


def _is_word_ch(ch):
    return ch.isalnum() or ch == "_"


def _at_kw(src, pos, kw):
    if not src.startswith(kw, pos):
        return False
    if kw.endswith("("):
        return True
    nxt = pos + len(kw)
    return nxt >= len(src) or not _is_word_ch(src[nxt])


def _parse_paren(src, pos):
    depth = 1
    i = pos
    n = len(src)
    while i < n:
        ch = src[i]
        if ch in ("'", '"'):
            q = ch
            i += 1
            while i < n:
                if src[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if src[i] == q:
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return src[pos:i], i + 1
        i += 1
    return src[pos:n], n


def _split_top_comma(s):
    depth = 0
    i = 0
    n = len(s)
    while i < n:
        ch = s[i]
        if ch in ("'", '"'):
            q = ch
            i += 1
            while i < n:
                if s[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if s[i] == q:
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth = max(0, depth - 1)
        elif ch == "," and depth == 0:
            return s[:i].strip(), s[i + 1:].strip()
        i += 1
    return s.strip(), None


def _unquote(s):
    s = s.strip()
    if len(s) >= 2 and s[0] in ("'", '"') and s[-1] == s[0]:
        return s[1:-1]
    return s


def _scan_block(src, start):
    depth = 0
    seps = []
    i = start
    n = len(src)
    while i < n:
        ch = src[i]
        if ch == "{" and src.startswith("{{--", i):
            end = src.find("--}}", i + 4)
            i = n if end < 0 else end + 4
            continue
        if ch != "@":
            i += 1
            continue
        if src.startswith("@@", i) or src.startswith("@{{", i):
            i += 2
            continue
        matched_close = False
        for kw in _BLOCK_CLOSERS:
            if _at_kw(src, i, kw):
                if depth == 0:
                    return i, len(kw), seps
                depth -= 1
                i += len(kw)
                matched_close = True
                break
        if matched_close:
            continue
        if depth == 0:
            if _at_kw(src, i, "@elseif("):
                arg, after = _parse_paren(src, i + 8)
                seps.append((i, "elseif", arg, after))
                i = after
                continue
            if _at_kw(src, i, "@else"):
                seps.append((i, "else", None, i + 5))
                i += 5
                continue
            if _at_kw(src, i, "@empty") and not src.startswith("@empty(", i):
                seps.append((i, "empty", None, i + 6))
                i += 6
                continue
        matched_open = False
        for kw in _BLOCK_OPENERS:
            if _at_kw(src, i, kw):
                depth += 1
                if kw.endswith("("):
                    _, i = _parse_paren(src, i + len(kw))
                else:
                    i += len(kw)
                    if i < n and src[i] == "(":
                        _, i = _parse_paren(src, i + 1)
                matched_open = True
                break
        if not matched_open:
            i += 1
    return n, 0, seps


class BladeAsmEmitter:
    def __init__(self):
        self.rodata = []
        self.text = []
        self.reg = []
        self.id = 0
        self.lbl = 0

    def next_lbl(self):
        self.lbl += 1
        return f".Lcv_{self.lbl}"

    def add_bytes(self, data: bytes):
        self.id += 1
        lbl = f".Lcvd_{self.id}"
        self.rodata.append(f"{lbl}:")
        for off in range(0, len(data), 16):
            chunk = data[off:off + 16]
            self.rodata.append("    .byte " + ",".join(str(b) for b in chunk))
        self.rodata.append("    .byte 0")
        return lbl, len(data)

    def emit_lit_out(self, text: str, out):
        if not text:
            return
        lbl, length = self.add_bytes(text.encode("utf-8"))
        out.append(f"    lea rdi, [rip + {lbl}]")
        out.append(f"    mov esi, {length}")
        out.append("    call av_out")

    def emit_call_str(self, fn: str, text: str, out):
        lbl, length = self.add_bytes(text.encode("utf-8"))
        out.append(f"    lea rdi, [rip + {lbl}]")
        out.append(f"    mov esi, {length}")
        out.append(f"    call {fn}")

    def compile_span(self, src: str, out: list):
        pos = 0
        n = len(src)
        lit_start = 0

        def flush_lit(end_pos):
            nonlocal lit_start
            if end_pos > lit_start:
                self.emit_lit_out(src[lit_start:end_pos], out)
            lit_start = end_pos

        while pos < n:
            ch = src[pos]
            if ch == "{":
                if src.startswith("{{--", pos):
                    flush_lit(pos)
                    end = src.find("--}}", pos + 4)
                    pos = n if end < 0 else end + 4
                    lit_start = pos
                    continue
                if src.startswith("{{", pos):
                    end = src.find("}}", pos + 2)
                    if end >= 0:
                        flush_lit(pos)
                        self.emit_call_str("av_cv_echo", src[pos + 2:end], out)
                        pos = end + 2
                        lit_start = pos
                        continue
                if src.startswith("{!!", pos):
                    end = src.find("!!}", pos + 3)
                    if end >= 0:
                        flush_lit(pos)
                        self.emit_call_str("av_cv_raw", src[pos + 3:end], out)
                        pos = end + 3
                        lit_start = pos
                        continue
                pos += 1
                continue

            if ch != "@":
                pos += 1
                continue

            if src.startswith("@@", pos):
                flush_lit(pos)
                self.emit_lit_out("@", out)
                pos += 2
                lit_start = pos
                continue
            if src.startswith("@{{", pos):
                flush_lit(pos)
                self.emit_lit_out("{{", out)
                pos += 3
                lit_start = pos
                continue

            cond_kind = None
            for k in ("@if(", "@unless(", "@isset(", "@empty(", "@auth", "@guest", "@can(", "@cannot(", "@error("):
                if _at_kw(src, pos, k):
                    cond_kind = k
                    break
            if cond_kind:
                flush_lit(pos)
                if cond_kind.endswith("("):
                    arg, body_start = _parse_paren(src, pos + len(cond_kind))
                else:
                    arg = ""
                    body_start = pos + len(cond_kind)
                    if body_start < n and src[body_start] == "(":
                        arg, body_start = _parse_paren(src, body_start + 1)
                close_pos, close_len, seps = _scan_block(src, body_start)
                l_end = self.next_lbl()
                l_next = self.next_lbl()
                if cond_kind == "@if(":
                    self.emit_call_str("av_cv_truthy", arg, out)
                    out.append(f"    test eax, eax\n    jz {l_next}")
                elif cond_kind == "@unless(":
                    self.emit_call_str("av_cv_truthy", arg, out)
                    out.append(f"    test eax, eax\n    jnz {l_next}")
                elif cond_kind == "@isset(":
                    self.emit_call_str("av_cv_isset", arg, out)
                    out.append(f"    test eax, eax\n    jz {l_next}")
                elif cond_kind == "@empty(":
                    self.emit_call_str("av_cv_truthy", arg, out)
                    out.append(f"    test eax, eax\n    jnz {l_next}")
                elif cond_kind == "@auth":
                    out.append(f"    call av_auth_id\n    test rax, rax\n    jz {l_next}")
                elif cond_kind == "@guest":
                    out.append(f"    call av_auth_id\n    test rax, rax\n    jnz {l_next}")
                elif cond_kind == "@can(":
                    self.emit_call_str("av_cv_can", arg, out)
                    out.append(f"    test eax, eax\n    jz {l_next}")
                elif cond_kind == "@cannot(":
                    self.emit_call_str("av_cv_can", arg, out)
                    out.append(f"    test eax, eax\n    jnz {l_next}")
                elif cond_kind == "@error(":
                    self.emit_call_str("av_cv_error", arg, out)
                    out.append(f"    test eax, eax\n    jz {l_next}")

                first_end = seps[0][0] if seps else close_pos
                self.compile_span(src[body_start:first_end], out)
                if seps:
                    out.append(f"    jmp {l_end}")
                out.append(f"{l_next}:")
                for idx, (spos, skind, sarg, safter) in enumerate(seps):
                    branch_end = seps[idx + 1][0] if idx + 1 < len(seps) else close_pos
                    if skind == "elseif":
                        l_next2 = self.next_lbl()
                        self.emit_call_str("av_cv_truthy", sarg, out)
                        out.append(f"    test eax, eax\n    jz {l_next2}")
                        self.compile_span(src[safter:branch_end], out)
                        out.append(f"    jmp {l_end}")
                        out.append(f"{l_next2}:")
                    elif skind == "else":
                        self.compile_span(src[safter:branch_end], out)
                if seps:
                    out.append(f"{l_end}:")
                pos = close_pos + close_len
                lit_start = pos
                continue

            if _at_kw(src, pos, "@foreach(") or _at_kw(src, pos, "@forelse("):
                is_forelse = src.startswith("@forelse(", pos)
                flush_lit(pos)
                arg, body_start = _parse_paren(src, pos + 9)
                close_pos, close_len, seps = _scan_block(src, body_start)
                s = arg.lstrip()
                if s.startswith("$"):
                    s = s[1:]
                m = re.match(r"[A-Za-z0-9_]+", s)
                coll = m.group(0) if m else ""
                empty_sep = next((sp for sp in seps if sp[1] == "empty"), None) if is_forelse else None
                body_end = empty_sep[0] if empty_sep else close_pos

                l_loop = self.next_lbl()
                l_done = self.next_lbl()
                l_after = self.next_lbl()
                l_end = self.next_lbl()
                out.append("    push r12")
                out.append("    push r13")
                out.append("    xor r13d, r13d")
                self.emit_call_str("av_cv_loop_begin", coll, out)
                out.append("    mov r12, rax")
                out.append(f"    test r12, r12\n    jz {l_after}")
                out.append(f"{l_loop}:")
                out.append("    mov rdi, r12\n    call av_cv_loop_next")
                out.append(f"    test eax, eax\n    jz {l_done}")
                out.append("    inc r13")
                self.compile_span(src[body_start:body_end], out)
                out.append(f"    jmp {l_loop}")
                out.append(f"{l_done}:")
                out.append("    mov rdi, r12\n    call av_cv_loop_end")
                out.append(f"{l_after}:")
                if empty_sep is not None:
                    out.append(f"    test r13, r13\n    jnz {l_end}")
                    self.compile_span(src[empty_sep[3]:close_pos], out)
                    out.append(f"{l_end}:")
                out.append("    pop r13")
                out.append("    pop r12")
                pos = close_pos + close_len
                lit_start = pos
                continue

            if _at_kw(src, pos, "@yield("):
                flush_lit(pos)
                arg, pos = _parse_paren(src, pos + 7)
                self.emit_call_str("av_cv_yield", arg, out)
                lit_start = pos
                continue
            if _at_kw(src, pos, "@include("):
                flush_lit(pos)
                arg, pos = _parse_paren(src, pos + 9)
                self.emit_call_str("av_cv_include", arg, out)
                lit_start = pos
                continue
            if _at_kw(src, pos, "@csrf"):
                flush_lit(pos)
                out.append("    call av_cv_csrf")
                pos += 5
                lit_start = pos
                continue
            if _at_kw(src, pos, "@method("):
                flush_lit(pos)
                arg, pos = _parse_paren(src, pos + 8)
                self.emit_call_str("av_cv_method", arg, out)
                lit_start = pos
                continue
            if _at_kw(src, pos, "@lang("):
                flush_lit(pos)
                arg, pos = _parse_paren(src, pos + 6)
                self.emit_call_str("av_cv_lang", arg, out)
                lit_start = pos
                continue
            if _at_kw(src, pos, "@json("):
                flush_lit(pos)
                arg, pos = _parse_paren(src, pos + 6)
                self.emit_call_str("av_cv_json", arg, out)
                lit_start = pos
                continue
            attr_map = {
                "@checked(": " checked", "@selected(": " selected",
                "@disabled(": " disabled", "@readonly(": " readonly",
                "@required(": " required",
            }
            matched_attr = False
            for akw, aval in attr_map.items():
                if _at_kw(src, pos, akw):
                    flush_lit(pos)
                    arg, pos = _parse_paren(src, pos + len(akw))
                    lbl, length = self.add_bytes(arg.encode("utf-8"))
                    albl, _ = self.add_bytes(aval.encode("utf-8"))
                    out.append(f"    lea rdi, [rip + {lbl}]")
                    out.append(f"    mov esi, {length}")
                    out.append(f"    lea rdx, [rip + {albl}]")
                    out.append("    call av_cv_attr")
                    lit_start = pos
                    matched_attr = True
                    break
            if matched_attr:
                continue
            if _at_kw(src, pos, "@extends("):
                flush_lit(pos)
                _, pos = _parse_paren(src, pos + 9)
                lit_start = pos
                continue
            if _at_kw(src, pos, "@section("):
                flush_lit(pos)
                arg, pos = _parse_paren(src, pos + 9)
                _, inline_val = _split_top_comma(arg)
                if inline_val is None:
                    end_sec = src.find("@endsection", pos)
                    pos = n if end_sec < 0 else end_sec + 11
                lit_start = pos
                continue

            pos += 1

        flush_lit(n)

    def compile_view(self, dot_name: str, src: str):
        sym = "av_cv_v_" + re.sub(r"[^A-Za-z0-9_]", "_", dot_name)
        trimmed = src.lstrip()
        body_out = []
        if _at_kw(trimmed, 0, "@extends("):
            layout_expr, _ = _parse_paren(trimmed, 9)
            pos = 0
            n = len(src)
            sec_idx = 0
            while pos < n:
                if src[pos] == "@" and _at_kw(src, pos, "@section("):
                    arg, after = _parse_paren(src, pos + 9)
                    sec_name, inline_expr = _split_top_comma(arg)
                    sec_name = _unquote(sec_name)
                    if inline_expr is not None:
                        nlbl, nlen = self.add_bytes(sec_name.encode("utf-8"))
                        elbl, elen = self.add_bytes(inline_expr.encode("utf-8"))
                        body_out.append(f"    lea rdi, [rip + {nlbl}]")
                        body_out.append(f"    mov esi, {nlen}")
                        body_out.append(f"    lea rdx, [rip + {elbl}]")
                        body_out.append(f"    mov ecx, {elen}")
                        body_out.append("    call av_cv_section_expr")
                        pos = after
                    else:
                        end_sec = src.find("@endsection", after)
                        if end_sec < 0:
                            break
                        sec_idx += 1
                        sec_fn = f"{sym}_sec_{sec_idx}"
                        sec_body = []
                        self.compile_span(src[after:end_sec], sec_body)
                        self.text.append(f"{sec_fn}:\n    sub rsp, 8\n" + "\n".join(sec_body) + "\n    add rsp, 8\n    ret\n")
                        nlbl, nlen = self.add_bytes(sec_name.encode("utf-8"))
                        body_out.append(f"    lea rdi, [rip + {nlbl}]")
                        body_out.append(f"    mov esi, {nlen}")
                        body_out.append(f"    lea rdx, [rip + {sec_fn}]")
                        body_out.append("    call av_cv_section_fn")
                        pos = end_sec + 11
                    continue
                pos += 1
            self.emit_call_str("av_cv_extends", layout_expr, body_out)
        else:
            self.compile_span(src, body_out)

        self.text.append(f".globl {sym}\n{sym}:\n    sub rsp, 8\n" + "\n".join(body_out) + "\n    add rsp, 8\n    ret\n")
        self.reg.append(f'compiled_view "{dot_name}", {sym}')


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else os.getcwd()
    views_dir = os.path.join(root, "resources", "views")
    out_path = os.path.join(root, "storage", "framework", "views", "compiled_views.s")
    if not os.path.isdir(views_dir):
        sys.stderr.write("resources/views directory not found.\n")
        sys.exit(1)
    emitter = BladeAsmEmitter()
    count = 0
    for dirpath, _, filenames in sorted(os.walk(views_dir)):
        for fn in sorted(filenames):
            if not fn.endswith(".html"):
                continue
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, views_dir).replace(os.sep, "/")
            dot = rel[:-5].replace("/", ".")
            with open(full, "r", encoding="utf-8") as f:
                emitter.compile_view(dot, f.read())
            count += 1
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    asm_src = [
        "# Auto-generated by `artisan view:cache` — do not edit by hand.",
        '.include "asmvel.inc"',
        "",
        ".section .rodata",
        *emitter.rodata,
        "",
        ".text",
        *emitter.text,
        "",
        *emitter.reg,
        "",
    ]
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(asm_src))
    print(count)


if __name__ == "__main__":
    main()
