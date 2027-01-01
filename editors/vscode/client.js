// The language server's client: LSP over the server's stdin and stdout, and
// what `l2 lsp` offers registered with VS Code.  Nothing but node and the
// editor's API is used, so the extension installs without npm.
'use strict';

const { spawn } = require('child_process');
const vscode = require('vscode');

const SELECTOR = [{ scheme: 'file', language: 'l2' }, { scheme: 'untitled', language: 'l2' }];
const MAX_RESTARTS = 5;         // in RESTART_WINDOW ms: a server that ends more often stays off
const RESTART_WINDOW = 180000;

// ---- Between LSP's objects and VS Code's

const position = (p) => new vscode.Position(p.line, p.character);
const range = (r) => new vscode.Range(position(r.start), position(r.end));
const location = (l) => new vscode.Location(vscode.Uri.parse(l.uri), range(l.range));
const textEdit = (e) => new vscode.TextEdit(range(e.range), e.newText);
const lspPosition = (p) => ({ line: p.line, character: p.character });
const lspRange = (r) => ({ start: lspPosition(r.start), end: lspPosition(r.end) });
const list = (value) => (Array.isArray(value) ? value : value ? [value] : []);

function markup(contents) {
  const text = typeof contents === 'string' ? contents : contents.value;
  return new vscode.MarkdownString(text);
}

function diagnostic(d) {
  // (LSP counts severities and symbol kinds from 1, VS Code from 0)
  const made = new vscode.Diagnostic(range(d.range), d.message, (d.severity || 1) - 1);
  made.source = d.source;
  made.code = d.code;
  return made;
}

function lspDiagnostic(d) {
  return { range: lspRange(d.range), message: d.message, severity: d.severity + 1, source: d.source, code: d.code };
}

function workspaceEdit(edit) {
  const made = new vscode.WorkspaceEdit();
  for (const [uri, edits] of Object.entries(edit.changes || {})) {
    made.set(vscode.Uri.parse(uri), edits.map(textEdit));
  }
  return made;
}

function documentSymbol(s) {
  const made = new vscode.DocumentSymbol(s.name, s.detail || '', s.kind - 1, range(s.range), range(s.selectionRange));
  made.children = list(s.children).map(documentSymbol);
  return made;
}

function completionItem(item) {
  const made = new vscode.CompletionItem(item.label, item.kind ? item.kind - 1 : undefined);
  made.detail = item.detail;
  if (item.documentation) {
    made.documentation = markup(item.documentation);
  }
  if (item.textEdit) {
    made.range = range(item.textEdit.range);
    made.insertText = item.textEdit.newText;
  } else if (item.insertText) {
    made.insertText = item.insertText;
  }
  if (item.insertTextFormat === 2 && made.insertText) {
    made.insertText = new vscode.SnippetString(made.insertText);
  }
  made.filterText = item.filterText;
  made.sortText = item.sortText;
  return made;
}

// ---- The client

class Client {
  // options: { command, args, trace: () => 'off' | 'messages' | 'verbose' }
  constructor(options, output) {
    this.options = options;
    this.output = output;
    this.subscriptions = [];
    this.diagnostics = vscode.languages.createDiagnosticCollection('l2');
    this.starts = [];
    this.hintsChanged = new vscode.EventEmitter();
    this.reset();
  }

  reset() {
    this.child = null;
    this.input = Buffer.alloc(0);
    this.nextId = 1;
    this.pending = new Map();
    this.capabilities = {};
  }

  // The server started and the open documents sent; rejects when it cannot run.
  async start() {
    this.stopping = false;
    this.starts.push(Date.now());
    const child = spawn(this.options.command, this.options.args, { stdio: ['pipe', 'pipe', 'pipe'] });
    this.child = child;
    const ended = new Promise((resolve, reject) => {
      child.on('error', reject);
      child.on('exit', (code, signal) => reject(new Error(`it ended (${signal || code})`)));
    });
    ended.catch((err) => this.ended(child, err));
    child.stdin.on('error', () => {});
    child.stderr.on('data', (data) => this.output.append(data.toString()));
    child.stdout.on('data', (data) => this.receive(child, data));
    const folder = (vscode.workspace.workspaceFolders || [])[0];
    const answer = await Promise.race([ended, this.request('initialize', {
      processId: process.pid,
      rootUri: folder ? folder.uri.toString() : null,
      capabilities: {
        workspace: { workspaceEdit: { documentChanges: false } },
        textDocument: { hover: { contentFormat: ['markdown'] } },
      },
    })]);
    this.capabilities = answer.capabilities || {};
    this.notify('initialized', {});
    this.listen();
    vscode.workspace.textDocuments.forEach((document) => this.opened(document));
  }

  async stop() {
    this.stopping = true;
    this.unlisten();
    const child = this.child;
    if (!child || child.exitCode !== null || child.signalCode !== null) {
      return;
    }
    const gone = new Promise((resolve) => child.once('exit', resolve));
    const timer = setTimeout(() => child.kill(), 2000);
    this.request('shutdown', null).then(() => this.notify('exit', null), () => {});
    await gone;
    clearTimeout(timer);
  }

  ended(child, err) {
    if (this.child !== child) {
      return;
    }
    const running = Object.keys(this.capabilities).length > 0;
    const waiting = [...this.pending.values()];
    this.reset();
    waiting.forEach(({ reject }) => reject(err));
    this.unlisten();
    if (this.stopping || !running) {
      return;
    }
    this.starts = this.starts.filter((time) => Date.now() - time < RESTART_WINDOW);
    if (this.starts.length > MAX_RESTARTS) {
      vscode.window.showErrorMessage(`L2: the language server keeps ending (${err.message}); ` +
        '"L2: Restart Language Server" starts it again.');
      return;
    }
    this.start().catch((again) => this.output.appendLine(`[the server could not be started again: ${again.message}]`));
  }

  // ---- Messages

  trace(direction, message) {
    const level = this.options.trace();
    if (level !== 'off') {
      const what = `${message.method || 'answer'}${message.id === undefined ? '' : ` (${message.id})`}`;
      this.output.appendLine(`${direction} ${what}${level === 'verbose' ? ` ${JSON.stringify(message)}` : ''}`);
    }
  }

  send(message) {
    if (!this.child) {
      return;
    }
    this.trace('->', message);
    const body = Buffer.from(JSON.stringify({ jsonrpc: '2.0', ...message }));
    this.child.stdin.write(Buffer.concat([Buffer.from(`Content-Length: ${body.length}\r\n\r\n`), body]));
  }

  notify(method, params) {
    this.send({ method, params });
  }

  request(method, params) {
    if (!this.child) {
      return Promise.reject(new Error('the server does not run'));
    }
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.send({ id, method, params });
    });
  }

  receive(child, data) {
    if (this.child !== child) {
      return;
    }
    this.input = Buffer.concat([this.input, data]);
    for (;;) {
      const head = this.input.indexOf('\r\n\r\n');
      const length = head < 0 ? null : /content-length: *(\d+)/i.exec(this.input.toString('latin1', 0, head));
      if (!length || this.input.length < head + 4 + Number(length[1])) {
        return;
      }
      const end = head + 4 + Number(length[1]);
      const message = JSON.parse(this.input.toString('utf8', head + 4, end));
      this.input = this.input.subarray(end);
      this.handle(message);
    }
  }

  handle(message) {
    this.trace('<-', message);
    if (message.method === undefined) {
      const waiting = this.pending.get(message.id);
      this.pending.delete(message.id);
      if (waiting && message.error) {
        waiting.reject(new Error(message.error.message));
      } else if (waiting) {
        waiting.resolve(message.result);
      }
    } else if (message.method === 'textDocument/publishDiagnostics') {
      this.diagnostics.set(vscode.Uri.parse(message.params.uri), message.params.diagnostics.map(diagnostic));
    } else if (message.method === 'window/logMessage') {
      this.output.appendLine(message.params.message);
    } else if (message.method === 'workspace/inlayHint/refresh') {
      this.hintsChanged.fire();
      this.send({ id: message.id, result: null });
    } else if (message.id !== undefined) {
      this.send({ id: message.id, error: { code: -32601, message: `no ${message.method}` } });
    }
  }

  // ---- The documents

  opened(document) {
    if (document.languageId === 'l2' && ['file', 'untitled'].includes(document.uri.scheme)) {
      this.notify('textDocument/didOpen', {
        textDocument: {
          uri: document.uri.toString(), languageId: 'l2', version: document.version, text: document.getText(),
        },
      });
    }
  }

  listen() {
    const l2 = (document) => vscode.languages.match(SELECTOR, document) > 0;
    const id = (document) => ({ uri: document.uri.toString() });
    const at = (document, where) => ({ textDocument: id(document), position: lspPosition(where) });
    // (a request's answer, null when it fails: the feature shows nothing)
    const ask = (method, params, made) => this.request(`textDocument/${method}`, params)
      .then((result) => (result ? made(result) : null));
    const on = (event, handler) => this.subscriptions.push(event(handler));
    const offer = (capability, register, provider, ...more) => {
      if (this.capabilities[capability]) {
        this.subscriptions.push(vscode.languages[register](SELECTOR, provider, ...more));
      }
    };

    on(vscode.workspace.onDidOpenTextDocument, (document) => this.opened(document));
    on(vscode.workspace.onDidChangeTextDocument, ({ document, contentChanges }) => {
      if (l2(document) && contentChanges.length > 0) {
        this.notify('textDocument/didChange', {
          textDocument: { ...id(document), version: document.version },
          contentChanges: contentChanges.map((c) => ({ range: lspRange(c.range), text: c.text })),
        });
      }
    });
    on(vscode.workspace.onDidSaveTextDocument, (document) => {
      if (l2(document)) {
        this.notify('textDocument/didSave', { textDocument: id(document) });
      }
    });
    on(vscode.workspace.onDidCloseTextDocument, (document) => {
      if (l2(document)) {
        this.notify('textDocument/didClose', { textDocument: id(document) });
        this.diagnostics.delete(document.uri);
      }
    });

    offer('hoverProvider', 'registerHoverProvider', {
      provideHover: (document, where) => ask('hover', at(document, where),
        (h) => new vscode.Hover(markup(h.contents), h.range && range(h.range))),
    });
    offer('definitionProvider', 'registerDefinitionProvider', {
      provideDefinition: (document, where) => ask('definition', at(document, where), (l) => list(l).map(location)),
    });
    offer('referencesProvider', 'registerReferenceProvider', {
      provideReferences: (document, where, context) => ask('references', { ...at(document, where), context },
        (l) => l.map(location)),
    });
    offer('renameProvider', 'registerRenameProvider', {
      provideRenameEdits: (document, where, newName) => ask('rename', { ...at(document, where), newName },
        workspaceEdit),
    });
    offer('completionProvider', 'registerCompletionItemProvider', {
      provideCompletionItems: (document, where) => ask('completion', at(document, where),
        (l) => new vscode.CompletionList(list(l.items || l).map(completionItem), Boolean(l.isIncomplete))),
    }, ...((this.capabilities.completionProvider || {}).triggerCharacters || []));
    offer('signatureHelpProvider', 'registerSignatureHelpProvider', {
      provideSignatureHelp: (document, where) => ask('signatureHelp', at(document, where), (h) => {
        const help = new vscode.SignatureHelp();
        help.signatures = h.signatures.map((s) => {
          const made = new vscode.SignatureInformation(s.label, s.documentation && markup(s.documentation));
          made.parameters = list(s.parameters).map((p) => new vscode.ParameterInformation(p.label));
          return made;
        });
        help.activeSignature = h.activeSignature || 0;
        help.activeParameter = h.activeParameter || 0;
        return help;
      }),
    }, ...((this.capabilities.signatureHelpProvider || {}).triggerCharacters || []));
    offer('documentSymbolProvider', 'registerDocumentSymbolProvider', {
      provideDocumentSymbols: (document) => ask('documentSymbol', { textDocument: id(document) },
        (l) => l.map((s) => (s.location
          ? new vscode.SymbolInformation(s.name, s.kind - 1, s.containerName || '', location(s.location))
          : documentSymbol(s)))),
    });
    offer('documentFormattingProvider', 'registerDocumentFormattingEditProvider', {
      provideDocumentFormattingEdits: (document, options) => ask('formatting',
        { textDocument: id(document), options }, (l) => l.map(textEdit)),
    });
    offer('codeActionProvider', 'registerCodeActionsProvider', {
      provideCodeActions: (document, where, context) => ask('codeAction', {
        textDocument: id(document),
        range: lspRange(where),
        context: { diagnostics: context.diagnostics.map(lspDiagnostic) },
      }, (l) => l.map((a) => {
        const made = new vscode.CodeAction(a.title, vscode.CodeActionKind.QuickFix);
        made.edit = a.edit && workspaceEdit(a.edit);
        made.diagnostics = list(a.diagnostics).map(diagnostic);
        return made;
      })),
    });
    offer('foldingRangeProvider', 'registerFoldingRangeProvider', {
      provideFoldingRanges: (document) => ask('foldingRange', { textDocument: id(document) },
        (l) => l.map((f) => new vscode.FoldingRange(f.startLine, f.endLine))),
    });
    offer('inlayHintProvider', 'registerInlayHintsProvider', {
      onDidChangeInlayHints: this.hintsChanged.event,
      provideInlayHints: (document, where) => ask('inlayHint', { textDocument: id(document), range: lspRange(where) },
        (l) => l.map((h) => {
          const made = new vscode.InlayHint(position(h.position), h.label, h.kind);
          made.paddingLeft = h.paddingLeft;
          made.paddingRight = h.paddingRight;
          return made;
        })),
    });
    const tokens = this.capabilities.semanticTokensProvider;
    if (tokens) {
      offer('semanticTokensProvider', 'registerDocumentSemanticTokensProvider', {
        provideDocumentSemanticTokens: (document) => ask('semanticTokens/full', { textDocument: id(document) },
          (t) => new vscode.SemanticTokens(Uint32Array.from(t.data))),
      }, new vscode.SemanticTokensLegend(tokens.legend.tokenTypes, tokens.legend.tokenModifiers));
    }
    if (this.capabilities.workspaceSymbolProvider) {
      this.subscriptions.push(vscode.languages.registerWorkspaceSymbolProvider({
        provideWorkspaceSymbols: (query) => this.request('workspace/symbol', { query }).then((l) => list(l).map(
          (s) => new vscode.SymbolInformation(s.name, s.kind - 1, s.containerName || '', location(s.location)))),
      }));
    }
  }

  unlisten() {
    this.subscriptions.splice(0).forEach((subscription) => subscription.dispose());
    this.diagnostics.clear();
  }

  dispose() {
    this.diagnostics.dispose();
  }
}

module.exports = { Client };
