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

function activate(context) {
  const diagCollection = vscode.languages.createDiagnosticCollection('asmvel');
  context.subscriptions.push(diagCollection);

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
