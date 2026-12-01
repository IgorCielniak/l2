// L2 for VS Code: starts the L2 language server (`l2 lsp`, LSP on
// stdin/stdout) for .sl files.  Highlighting, indentation and snippets come
// from the manifest and work without it.
'use strict';

const vscode = require('vscode');

let client = null;
let output = null;

function serverOptions(config) {
  return {
    command: config.get('serverCommand', 'l2'),
    args: config.get('serverArgs', ['lsp']),
    options: { env: process.env },
  };
}

async function startClient(context) {
  const config = vscode.workspace.getConfiguration('l2');
  if (!config.get('enableLanguageServer', true)) {
    return;
  }
  let languageclient;
  try {
    languageclient = require('vscode-languageclient/node');
  } catch (err) {
    vscode.window.showWarningMessage(
      'L2: vscode-languageclient is not installed (run npm install in editors/vscode); ' +
      'the language server is off.');
    return;
  }
  if (!output) {
    output = vscode.window.createOutputChannel('L2 Language Server');
    context.subscriptions.push(output);
  }
  const clientOptions = {
    documentSelector: [
      { scheme: 'file', language: 'l2' },
      { scheme: 'untitled', language: 'l2' },
    ],
    synchronize: {
      fileEvents: vscode.workspace.createFileSystemWatcher('**/*.sl'),
    },
    outputChannel: output,
  };
  client = new languageclient.LanguageClient(
    'l2', 'L2 Language Server', serverOptions(config), clientOptions);
  try {
    await client.start();
  } catch (err) {
    client = null;
    vscode.window.showErrorMessage(
      `L2: could not start the language server (${config.get('serverCommand', 'l2')} ` +
      `${config.get('serverArgs', ['lsp']).join(' ')}): ${err && err.message ? err.message : err}. ` +
      'Set l2.serverCommand to the l2 script of your checkout.');
  }
}

async function stopClient() {
  if (client) {
    const running = client;
    client = null;
    try {
      await running.stop();
    } catch (err) {
      // already gone
    }
  }
}

async function activate(context) {
  context.subscriptions.push(
    vscode.commands.registerCommand('l2.restartServer', async () => {
      await stopClient();
      await startClient(context);
    }),
    vscode.workspace.onDidChangeConfiguration(async (event) => {
      if (event.affectsConfiguration('l2.serverCommand') ||
          event.affectsConfiguration('l2.serverArgs') ||
          event.affectsConfiguration('l2.enableLanguageServer')) {
        await stopClient();
        await startClient(context);
      }
    }),
  );
  await startClient(context);
}

function deactivate() {
  return stopClient();
}

module.exports = { activate, deactivate };
