'use strict';
const vscode = require('vscode');
const { execFile } = require('child_process');
const path = require('path');
const fs = require('fs');

function findAnvil(docUri) {
  const folder = vscode.workspace.getWorkspaceFolder(docUri);
  if (folder) {
    const local = path.join(folder.uri.fsPath, 'anvil');
    if (fs.existsSync(local)) return local;
  }
  return 'anvil';
}

function loadBundledDocs(extPath) {
  const docs = new Map();
  const candidates = [
    path.join(extPath, 'docs', 'registry', 'docs'),
    path.join(extPath, '..', '..', 'docs', 'registry', 'docs')
  ];
  const dir = candidates.find(d => fs.existsSync(d));
  if (!dir) return docs;
  for (const f of fs.readdirSync(dir)) {
    if (!f.endsWith('.json')) continue;
    try {
      const pkg = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
      for (const m of (pkg.macros || [])) {
        if (!docs.has(m.name)) {
          docs.set(m.name, {
            kind: vscode.CompletionItemKind.Snippet,
            detail: `${m.name} ${m.params || ''}`.trim(),
            doc: m.doc || `Macro from asmvel/${pkg.name}`
          });
        }
      }
      for (const s of (pkg.symbols || [])) {
        if (!docs.has(s.name)) {
          docs.set(s.name, {
            kind: vscode.CompletionItemKind.Function,
            detail: `${s.name} (asmvel/${pkg.name})`,
            doc: s.doc || `Exported symbol in ${s.file}:${s.line}`
          });
        }
      }
    } catch (_) {}
  }
  return docs;
}

function activate(context) {
  const diagCollection = vscode.languages.createDiagnosticCollection('asmvel');
  context.subscriptions.push(diagCollection);
  const symbolDocs = loadBundledDocs(context.extensionPath);

  context.subscriptions.push(
    vscode.languages.registerHoverProvider('asmvel', {
      provideHover(doc, pos) {
        const range = doc.getWordRangeAtPosition(pos, /[A-Za-z0-9_.]+/);
        if (!range) return null;
        const info = symbolDocs.get(doc.getText(range));
        if (!info) return null;
        const md = new vscode.MarkdownString();
        md.appendCodeblock(info.detail, 'asmvel');
        md.appendMarkdown('\n' + info.doc);
        return new vscode.Hover(md, range);
      }
    }),
    vscode.languages.registerCompletionItemProvider('asmvel', {
      provideCompletionItems() {
        const items = [];
        for (const [name, info] of symbolDocs.entries()) {
          const item = new vscode.CompletionItem(name, info.kind);
          item.detail = info.detail;
          item.documentation = new vscode.MarkdownString(info.doc);
          items.push(item);
        }
        return items;
      }
    }, '_', '.'),
    vscode.languages.registerCodeActionsProvider('asmvel', {
      provideCodeActions(doc, _range, ctx) {
        const fixes = [];
        for (const d of ctx.diagnostics) {
          const ln = d.range.start.line;
          const lineText = doc.lineAt(ln).text;
          const indent = (lineText.match(/^\s*/) || [''])[0];
          if (d.code === 'MEM002' && /malloc@PLT/.test(lineText)) {
            const act = new vscode.CodeAction('Replace raw malloc@PLT with auto-freed av_alloc arena', vscode.CodeActionKind.QuickFix);
            act.edit = new vscode.WorkspaceEdit();
            act.edit.replace(doc.uri, doc.lineAt(ln).range, lineText.replace(/malloc@PLT/, 'av_alloc'));
            act.diagnostics = [d];
            fixes.push(act);
          } else if (d.code === 'MEM005') {
            const act = new vscode.CodeAction('Insert null guard (test rax, rax / jz) before dereference', vscode.CodeActionKind.QuickFix);
            act.edit = new vscode.WorkspaceEdit();
            act.edit.insert(doc.uri, new vscode.Position(ln, 0), `${indent}test rax, rax\n${indent}jz .Lnull_guard\n`);
            act.diagnostics = [d];
            fixes.push(act);
          } else if (d.code === 'MEM004') {
            const act = new vscode.CodeAction('Replace unsafe C copy with bounds-checked av_slice_copy_safe', vscode.CodeActionKind.QuickFix);
            act.edit = new vscode.WorkspaceEdit();
            act.edit.replace(doc.uri, doc.lineAt(ln).range, `${indent}# pass (rdi=dst, rsi=dst_cap, rdx=src, rcx=src_len)\n${indent}call av_slice_copy_safe`);
            act.diagnostics = [d];
            fixes.push(act);
          }
        }
        return fixes;
      }
    })
  );

  function lintDocument(doc) {
    if (!doc || doc.languageId !== 'asmvel' || doc.uri.scheme !== 'file') return;
    const anvil = findAnvil(doc.uri);
    execFile(anvil, ['check', '--json', doc.uri.fsPath], { timeout: 5000 }, (_err, stdout) => {
      let items = [];
      try { items = JSON.parse(stdout || '[]'); } catch (_) { items = []; }
      const diags = items.map(it => {
        const ln = Math.max(0, (Number(it.line) || 1) - 1);
        const lineText = ln < doc.lineCount ? doc.lineAt(ln).text : '';
        const range = new vscode.Range(ln, 0, ln, Math.max(1, lineText.length));
        const sev = it.severity === 'error' ? vscode.DiagnosticSeverity.Error : vscode.DiagnosticSeverity.Warning;
        const d = new vscode.Diagnostic(range, `[${it.code}] ${it.message}`, sev);
        d.source = 'anvil check';
        d.code = it.code;
        return d;
      });
      diagCollection.set(doc.uri, diags);
    });
  }

  context.subscriptions.push(
    vscode.workspace.onDidOpenTextDocument(lintDocument),
    vscode.workspace.onDidSaveTextDocument(lintDocument),
    vscode.workspace.onDidCloseTextDocument(doc => diagCollection.delete(doc.uri))
  );
  vscode.workspace.textDocuments.forEach(lintDocument);

  const runTerminal = (title, cmd) => {
    const term = vscode.window.createTerminal({ name: title });
    term.show();
    term.sendText(cmd);
  };
  context.subscriptions.push(
    vscode.commands.registerCommand('asmvel.check', () => runTerminal('Asmvel Check', 'anvil check --strict')),
    vscode.commands.registerCommand('asmvel.test',  () => runTerminal('Asmvel Tests', 'anvil test:unit')),
    vscode.commands.registerCommand('asmvel.build', () => runTerminal('Asmvel Build', 'anvil build'))
  );
}

function deactivate() {}
module.exports = { activate, deactivate };
