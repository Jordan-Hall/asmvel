// Shared theme toggle, syntax highlighter, copy buttons, Cmd+K search palette, tabs & installer
(function () {
  const saved = localStorage.getItem('asmvel-theme');
  document.documentElement.setAttribute('data-theme', saved || 'dark');

  const DOC_INDEX = [
    { title: 'Installation & Quickstart', desc: 'Install pure-assembly anvil on Linux, macOS, Windows, or Embedded', slug: 'installation', tag: 'Docs' },
    { title: 'Architecture & Request Lifecycle', desc: 'Prefork + epoll workers, bump arena, SHF_GNU_RETAIN sections, dead-stripping', slug: 'architecture', tag: 'Docs' },
    { title: 'Anvil CLI & Generators', desc: 'build, serve:tls, view:cache, doc, package:install, ai:diagnose, nested make:*', slug: 'anvil-cli', tag: 'Docs' },
    { title: 'Assembly DSL (asmvel.inc)', desc: 'controller_fn, action_fn, json_obj, route_group, validate, SysV ABI rules', slug: 'assembly-dsl', tag: 'Docs' },
    { title: 'Routing & Middleware', desc: '6-level nested route_group, params {id}, api_resource, onion middleware, CORS', slug: 'routing', tag: 'Docs' },
    { title: 'Requests, Bodies & JSON', desc: 'RFC 8259 DOM, SIMD JSON, form-urlencoded, multipart uploads, chunked bodies', slug: 'requests', tag: 'Docs' },
    { title: 'HTTP/1.1, HTTP/2, HTTP/3 & TLS 1.3', desc: 'OpenSSL 3.5 QUICv1 + QPACK, ALPN h2, X25519MLKEM768, zstd/br/gzip, RFC 9457/9530', slug: 'protocols', tag: 'Docs' },
    { title: 'Validation & Localization', desc: 'All 37 validation rules, custom rules, 422 JSON, lang/*.json & locale middleware', slug: 'validation', tag: 'Docs' },
    { title: 'Asmvel ORM & Multi-Database', desc: 'SQLite WAL, pure-asm MySQL 8.4 & PostgreSQL SCRAM-SHA-256, eager loading, migrations', slug: 'orm', tag: 'Docs' },
    { title: 'Authentication, Security & Crypto', desc: 'Argon2id RFC 9106, bcrypt, AES-256-CBC/HMAC, sessions, CSRF, gates, signed URLs', slug: 'auth-crypto', tag: 'Docs' },
    { title: 'AOT Templates & Inertia.js v1/v2', desc: 'Pure x86-64 AOT view compiler (view:cache), directives, full Inertia server spec', slug: 'views-inertia', tag: 'Docs' },
    { title: 'Storage & Native S3 / R2 Client', desc: 'public/local/memory/s3 disks, content-sniffed uploads, AWS SigV4 S3/R2/MinIO', slug: 'storage-s3', tag: 'Docs' },
    { title: 'Queues, Events, Mail, Cache & RPC', desc: 'DB/Redis queues, scheduler, sync/queued events, SMTPS/STARTTLS, JSON-RPC 2.0 & gRPC', slug: 'async-rpc', tag: 'Docs' },
    { title: 'Cross-Platform Runtime, AI & Packages', desc: 'All 7 live pure-assembly OS/ISA targets, Embedded <64K, ai:diagnose, direct GitHub', slug: 'platforms-ai', tag: 'Docs' },
    { title: 'Testing Framework & Official Standards', desc: 'Pure-assembly test_case, in-process E2E HTTP tests, tests/specs/ RFC vectors', slug: 'testing-specs', tag: 'Docs' }
  ];

  // Lightweight safe syntax highlighter for Asmvel .s, Bash/CLI, ENV/INI, HTML
  window.highlightCode = function (pre) {
    if (!pre || pre.dataset.hl === '1') return;
    const raw = pre.textContent;
    const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
    const lines = raw.split('\n').map(line => {
      // Split comment at # (outside quotes)
      let inQ = false, qCh = '', cIdx = -1;
      for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (inQ) {
          if (ch === '\\') { i++; continue; }
          if (ch === qCh) inQ = false;
        } else if (ch === '"' || ch === "'") {
          inQ = true; qCh = ch;
        } else if (ch === '#' && (i === 0 || line[i - 1] === ' ' || line[i - 1] === '\t')) {
          cIdx = i; break;
        }
      }
      const codePart = cIdx >= 0 ? line.slice(0, cIdx) : line;
      const cmtPart = cIdx >= 0 ? `<span class="tok-cmt">${esc(line.slice(cIdx))}</span>` : '';

      // Tokenize strings first so keywords inside strings aren't recolored
      const tokens = [];
      let s = esc(codePart).replace(/(&quot;|")([^"\\]*(\\.[^"\\]*)*)(&quot;|")|(&#39;|')([^'\\]*(\\.[^'\\]*)*)(&#39;|')/g, m => {
        const idx = tokens.push(`<span class="tok-str">${m}</span>`) - 1;
        return `\x00S${idx}\x00`;
      });

      // Directives (.include, .globl, .section, .text, .rodata, .macro)
      s = s.replace(/(^|\s)(\.(?:include|globl|section|text|rodata|bss|data|equ|macro|endm|weak|asciz|ascii|byte|quad|balign))\b/g, '$1<span class="tok-dir">$2</span>');
      // Asmvel DSL & CLI commands
      s = s.replace(/\b(controller_fn|action_fn|controller|end_fn|route_group|end_group|api_resource|route|model|belongs_to|has_many|command|listener|queued_listener|global_middleware|rpc_method|grpc_method|query|q_with|q_where|q_order_by|q_latest|q_limit|q_paginate_json|respond_json|respond_status|json_obj|json_begin|json_end|json_field_lit|json_field_str|json_field_int|json_field_bool|json_str|json_int|json_input|validate|param|input|file_upload|raw_body|abort_if_zero|problem_abort|early_hints|sse_begin|sse_event|cache_control|storage_write|storage_get|inertia_lit|inertia_render|strlit|cstr|fn_begin|pub|async|fn|func|class|public|function|return|let|if|else)\b/g, '<span class="tok-kw">$1</span>');
      // Shell prompt & anvil/curl/git commands
      s = s.replace(/(^|\s)(\$|anvil|curl|make|git|irm)\b/g, '$1<span class="tok-cmd">$2</span>');
      // CPU Registers & x86-64/ARM64/RISC-V instructions
      s = s.replace(/\b(rax|rbx|rcx|rdx|rsi|rdi|rbp|rsp|r8|r9|r10|r11|r12|r13|r14|r15|eax|ebx|ecx|edx|esi|edi|mov|lea|call|ret|push|pop|sub|add|cmp|test|jmp|jz|jnz|je|jne|syscall|svc|ecall)\b/g, '<span class="tok-reg">$1</span>');
      // Numbers
      s = s.replace(/\b(0x[0-9a-fA-F]+|\d+(?:\.\d+)?)\b/g, '<span class="tok-num">$1</span>');

      s = s.replace(/\x00S(\d+)\x00/g, (_, i) => tokens[+i]);
      return s + cmtPart;
    });
    pre.innerHTML = lines.join('\n');
    pre.dataset.hl = '1';
  };

  window.enhanceCodeWindows = function (root) {
    (root || document).querySelectorAll('.code-window').forEach(win => {
      win.querySelectorAll('pre.code-body').forEach(pre => window.highlightCode(pre));
      const bar = win.querySelector('.code-tabs');
      if (bar && !bar.querySelector('.code-copy-inline') && !bar.querySelector('#symFilter')) {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'code-copy-inline';
        btn.textContent = 'Copy';
        btn.onclick = () => {
          const active = win.querySelector('pre.code-pane.active') || win.querySelector('pre.code-body');
          if (!active) return;
          navigator.clipboard?.writeText(active.textContent);
          btn.textContent = 'Copied';
          btn.classList.add('copied');
          setTimeout(() => { btn.textContent = 'Copy'; btn.classList.remove('copied'); }, 1200);
        };
        bar.appendChild(btn);
      }
    });
  };

  const LEARN_INDEX = [
    { title: 'Course: 01. CPU, Registers & Instructions', desc: 'Interactive register simulator — learn what rax, rdi, rsi, rsp really do', slug: '01-registers', tag: 'Course' },
    { title: 'Course: 02. Memory, Pointers & Slices', desc: 'lea vs mov, [rax] dereferencing, and why (ptr, len) beats null-terminated strings', slug: '02-memory-slices', tag: 'Course' },
    { title: 'Course: 03. Control Flow, Comparisons & Loops', desc: 'cmp, test, je/jne, CPU flags, and GAS local numeric labels', slug: '03-control-flow', tag: 'Course' },
    { title: 'Course: 04. Functions, Stack & SysV ABI', desc: 'Interactive stack frame — calling convention & the 16-byte alignment rule', slug: '04-functions-abi', tag: 'Course' },
    { title: 'Course: 05. Talking to the Kernel (syscalls & PAL)', desc: 'Write a 12-line raw syscall program and see how Asmvel runs on all 7 targets', slug: '05-syscalls-pal', tag: 'Course' },
    { title: 'Course: 06. Your First Asmvel App & DSL', desc: 'Build a 95 KiB web API in 0.10s using route_group, controller_fn, and json_obj', slug: '06-first-asmvel-app', tag: 'Course' },
    { title: 'Course: 07. Requests, Validation & RFC 9457', desc: 'Parse route params, JSON, multipart uploads, validate rules, and return Problem Details', slug: '07-requests-validation', tag: 'Course' },
    { title: 'Course: 08. Databases & Asmvel ORM', desc: 'Declare models, eager load relations without N+1, paginate, and switch SQLite/MySQL/Postgres', slug: '08-orm-databases', tag: 'Course' },
    { title: 'Course: 09. AOT Views, Inertia, Auth & S3/R2', desc: 'Compile templates AOT, drive SPAs with Inertia.js, secure with Argon2id, upload to R2/S3', slug: '09-views-auth-s3', tag: 'Course' },
    { title: 'Course: 10. Pure-Asm Testing, HTTP/3 & Packages', desc: 'Write microsecond pure-assembly tests, serve HTTP/3 QUIC, and publish packages', slug: '10-testing-ship', tag: 'Course' }
  ];

  function getBasePath() {
    const p = location.pathname;
    if (/\/(docs|learn|benchmarks|packages|skills)(\/|$)/.test(p)) return '../';
    return './';
  }

  function setupCmdK() {
    const actions = document.querySelector('.top-actions');
    if (!actions) return;
    const base = getBasePath();
    const trigger = document.createElement('button');
    trigger.type = 'button';
    trigger.className = 'search-trigger';
    trigger.innerHTML = '<span>Search docs &amp; packages</span><span class="search-kbd">&#8984;K</span>';
    actions.insertBefore(trigger, actions.firstChild);

    const backdrop = document.createElement('div');
    backdrop.className = 'cmdk-backdrop';
    backdrop.innerHTML = `
      <div class="cmdk-modal" role="dialog" aria-modal="true">
        <div class="cmdk-head">
          <input class="cmdk-input" id="cmdkInput" type="search" placeholder="Search 14 docs guides, 20 packages, protocols, macros...">
          <button class="btn-ghost" id="cmdkClose" type="button" style="padding:4px 8px;font-size:11.5px">ESC</button>
        </div>
        <div class="cmdk-list" id="cmdkList"></div>
      </div>`;
    document.body.appendChild(backdrop);

    let items = [
      ...LEARN_INDEX.map(l => ({ title: l.title, desc: l.desc, tag: l.tag, href: `${base}learn/#${l.slug}` })),
      ...DOC_INDEX.map(d => ({ title: d.title, desc: d.desc, tag: d.tag, href: `${base}docs/#${d.slug}` }))
    ];

    fetch(`${base}registry/index.json`).then(r => r.json()).then(reg => {
      (reg.packages || []).forEach(p => {
        items.push({
          title: `asmvel/${p.name}`,
          desc: p.description,
          tag: `${p.symbol_count} syms`,
          href: `${base}packages/#pkg=${encodeURIComponent(p.name)}`
        });
      });
    }).catch(() => {});

    const input = backdrop.querySelector('#cmdkInput');
    const list = backdrop.querySelector('#cmdkList');
    const render = () => {
      const q = (input.value || '').trim().toLowerCase();
      const hits = items.filter(it => !q || (it.title + ' ' + it.desc + ' ' + it.tag).toLowerCase().includes(q)).slice(0, 14);
      list.innerHTML = hits.length ? hits.map(it => `
        <a class="cmdk-item" href="${it.href}">
          <div><strong>${it.title}</strong><span>${it.desc}</span></div>
          <span class="cmdk-tag">${it.tag}</span>
        </a>`).join('') : '<div style="padding:18px;color:var(--fg-faint);font-size:13px">No matching docs or packages.</div>';
      list.querySelectorAll('a').forEach(a => a.addEventListener('click', () => close()));
    };
    const open = () => { backdrop.classList.add('open'); input.value = ''; render(); setTimeout(() => input.focus(), 10); };
    const close = () => backdrop.classList.remove('open');

    trigger.onclick = open;
    backdrop.querySelector('#cmdkClose').onclick = close;
    backdrop.addEventListener('click', e => { if (e.target === backdrop) close(); });
    input.addEventListener('input', render);
    document.addEventListener('keydown', e => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); backdrop.classList.contains('open') ? close() : open(); }
      else if (e.key === 'Escape' && backdrop.classList.contains('open')) close();
    });
  }

  function setupMobileNav() {
    const topInner = document.querySelector('.topbar-inner');
    const actions = document.querySelector('.top-actions');
    const nav = document.querySelector('.topnav');
    if (!topInner || !actions || !nav) return;
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'mob-menu-btn';
    btn.setAttribute('aria-label', 'Toggle navigation');
    btn.textContent = 'Menu';
    actions.appendChild(btn);

    const drawer = document.createElement('nav');
    drawer.className = 'mob-drawer';
    drawer.innerHTML = nav.innerHTML;
    document.body.appendChild(drawer);

    btn.onclick = () => {
      const open = drawer.classList.toggle('open');
      btn.textContent = open ? 'Close' : 'Menu';
    };
    drawer.querySelectorAll('a').forEach(a => a.addEventListener('click', () => {
      drawer.classList.remove('open');
      btn.textContent = 'Menu';
    }));
  }

  document.addEventListener('DOMContentLoaded', () => {
    const tbtn = document.getElementById('themeBtn');
    if (tbtn) {
      const syncLabel = () => {
        const dark = document.documentElement.getAttribute('data-theme') === 'dark';
        tbtn.textContent = dark ? 'Light' : 'Dark';
      };
      syncLabel();
      tbtn.onclick = () => {
        const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
        document.documentElement.setAttribute('data-theme', next);
        localStorage.setItem('asmvel-theme', next);
        syncLabel();
      };
    }

    // Installer tabs (only bind buttons declaring data-os so page-specific handlers aren't clobbered)
    const installCmds = {
      unix: 'curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh',
      win:  'irm https://jordan-hall.github.io/asmvel/install.ps1 | iex',
      emb:  'curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh -s -- --target=embedded'
    };
    const cmdEl = document.getElementById('installCmd');
    if (cmdEl) {
      document.querySelectorAll('.install-tab[data-os]').forEach(btn => {
        btn.onclick = () => {
          document.querySelectorAll('.install-tab[data-os]').forEach(b => b.classList.remove('active'));
          btn.classList.add('active');
          if (installCmds[btn.dataset.os]) cmdEl.textContent = installCmds[btn.dataset.os];
        };
      });
      const copyBtn = document.getElementById('copyInstall');
      if (copyBtn) {
        copyBtn.onclick = () => {
          navigator.clipboard?.writeText(cmdEl.textContent);
          copyBtn.textContent = 'Copied';
          copyBtn.classList.add('copied');
          setTimeout(() => { copyBtn.textContent = 'Copy'; copyBtn.classList.remove('copied'); }, 1400);
        };
      }
    }

    // 60fps Scroll Reveal Observer & Animated Metric Counters
    const reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const reveals = document.querySelectorAll('.reveal');
    if (reveals.length) {
      if (reduced || !('IntersectionObserver' in window)) {
        reveals.forEach(el => el.classList.add('in'));
      } else {
        const io = new IntersectionObserver(entries => {
          entries.forEach(en => {
            if (en.isIntersecting) {
              en.target.classList.add('in');
              io.unobserve(en.target);
            }
          });
        }, { threshold: 0.1, rootMargin: '0px 0px -30px 0px' });
        reveals.forEach(el => io.observe(el));
      }
    }

    const counters = document.querySelectorAll('[data-count-to]');
    if (counters.length && !reduced && 'IntersectionObserver' in window) {
      const cio = new IntersectionObserver(entries => {
        entries.forEach(en => {
          if (!en.isIntersecting) return;
          const el = en.target;
          cio.unobserve(el);
          const target = parseFloat(el.dataset.countTo);
          const prefix = el.dataset.countPrefix || '';
          const suffix = el.dataset.countSuffix || '';
          const commas = el.dataset.countCommas === '1';
          const dur = 950;
          const start = performance.now();
          const tick = now => {
            const p = Math.min(1, (now - start) / dur);
            const eased = 1 - Math.pow(1 - p, 3);
            const val = Math.round(target * eased);
            const txt = commas ? val.toLocaleString('en-US') : String(val);
            el.textContent = prefix + txt + suffix;
            if (p < 1) requestAnimationFrame(tick);
          };
          requestAnimationFrame(tick);
        });
      }, { threshold: 0.25 });
      counters.forEach(el => cio.observe(el));
    }

    // Code window tabs
    document.querySelectorAll('.code-tab[data-group]').forEach(btn => {
      btn.onclick = () => {
        const g = btn.dataset.group, t = btn.dataset.tab;
        document.querySelectorAll(`.code-tab[data-group="${g}"]`).forEach(b => b.classList.toggle('active', b === btn));
        document.querySelectorAll(`.code-pane[data-group="${g}"]`).forEach(p => p.classList.toggle('active', p.dataset.pane === t));
      };
    });

    window.enhanceCodeWindows(document);
    setupCmdK();
    setupMobileNav();
    initGlobalBenchHydration();
  });

  function computeBenchTokens(j) {
    const rows = Array.isArray(j.chirper_local) ? j.chirper_local : [];
    const edge = rows.find(x => x.id === 'asmvel-edge') || rows[0] || {};
    const nat = rows.find(x => x.id === 'asmvel-native') || {};
    const rust = rows.find(x => x.id === 'laravel-rust') || {};
    const go = rows.find(x => x.id === 'laravel-go') || {};
    const arena = j.http_arena || {};
    const base11 = (arena.profiles || []).find(p => p.name === 'baseline11') || {};
    const real = j.realistic || {};
    const binKib = edge.binary_mib ? Math.round(edge.binary_mib * 1024) : 109;
    const rustRatio = (rust.binary_mib && edge.binary_mib) ? Math.round(rust.binary_mib / edge.binary_mib) : 295;
    const vsRust = (edge.peak_rps && rust.peak_rps) ? (edge.peak_rps / rust.peak_rps).toFixed(2) : '2.25';
    const vsGo = (edge.peak_rps && go.peak_rps) ? (edge.peak_rps / go.peak_rps).toFixed(2) : '4.08';
    const env = j.environment || {};
    const hostSummary = [
      env.host_cpu,
      env.host_ram_gib ? `${env.host_ram_gib} GiB RAM` : '',
      env.host_os || '',
      env.app_limit ? `container ${env.app_limit}` : ''
    ].filter(Boolean).join(' · ');
    return {
      'version': j.version || 'v0.7.0',
      'source': j.source || '',
      'host-cpu': env.host_cpu || '',
      'host-ram': env.host_ram_gib ? `${env.host_ram_gib} GiB` : '—',
      'host-os': [env.host_os, env.host_kernel].filter(Boolean).join(' / ') || 'Linux',
      'host-arch': env.host_arch || 'x86_64',
      'host-docker': env.docker_version || 'Docker',
      'host-runner': env.runner || j.source || '',
      'host-limit': env.app_limit || '--cpus=1 --memory=4g',
      'host-summary': hostSummary,
      'updated-at': j.updated_at || '',
      'chirper-edge-rps': edge.peak_rps ? `${edge.peak_rps.toLocaleString('en-US')} RPS` : '8,328.8 RPS',
      'chirper-edge-rps-num': edge.peak_rps ? edge.peak_rps.toLocaleString('en-US') : '8,328.8',
      'chirper-native-rps': nat.peak_rps ? `${nat.peak_rps.toLocaleString('en-US')}+ RPS` : '5,016.6+ RPS',
      'chirper-bin-kib': `${binKib} KiB`,
      'chirper-bin-exec': `${binKib} KiB native executable`,
      'chirper-bin-sub': `${rustRatio}× smaller than Rust release builds; ${edge.peak_ram_mib || 16.8} MiB peak RAM.`,
      'chirper-bin-label': `Chirper binary (${rustRatio}× smaller than Rust)`,
      'chirper-build-s': edge.build_s ? `${Number(edge.build_s).toFixed(2)} s` : '0.10 s',
      'chirper-vs-rust': `${vsRust}×`,
      'chirper-vs-go': `${vsGo}×`,
      'arena-baseline-rps': base11.rps ? `${Math.round(base11.rps).toLocaleString('en-US')} RPS` : '78,415 RPS',
      'arena-baseline-ram': base11.ram_mib ? `HttpArena baseline11 (${base11.ram_mib} MiB RAM)` : 'HttpArena baseline11 (4.86 MiB RAM)',
      'grpc-rps': real.grpc_rps ? `${Math.round(real.grpc_rps).toLocaleString('en-US')} RPS` : '7,824 RPS',
      'provenance': `${j.source || 'CI Benchmark'} · ${j.version || ''} · ${hostSummary} · updated ${(j.updated_at || '').replace('T', ' ').replace('Z', ' UTC')}`
    };
  }

  window.applyBenchElements = function (root, data) {
    if (!data) return;
    const tokens = computeBenchTokens(data);
    (root || document).querySelectorAll('[data-bench]').forEach(el => {
      const key = el.getAttribute('data-bench');
      if (Object.prototype.hasOwnProperty.call(tokens, key) && tokens[key]) {
        el.textContent = tokens[key];
      }
    });
    if (tokens.version) {
      (root || document).querySelectorAll('.brand-ver').forEach(el => {
        if (/^v\d+\./.test(el.textContent.trim())) el.textContent = tokens.version;
      });
    }
  };

  function initGlobalBenchHydration() {
    const base = getBasePath();
    window.ASMVEL_BENCH_PROMISE = fetch(`${base}benchmarks/results.json`)
      .then(r => r.ok ? r.json() : null)
      .then(data => {
        if (data) {
          window.ASMVEL_BENCH_DATA = data;
          window.applyBenchElements(document, data);
        }
        return data;
      })
      .catch(() => null);
  }

  window.copyText = function (el, txt) {
    navigator.clipboard?.writeText(txt);
    const orig = el.textContent;
    el.textContent = 'Copied!';
    setTimeout(() => { el.textContent = orig; }, 1100);
  };
})();
