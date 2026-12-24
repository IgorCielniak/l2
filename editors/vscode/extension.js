// L2 for VS Code: starts the L2 language server (`l2 lsp`) for .sl files
// with the client in client.js.  Highlighting, indentation and snippets come
// from the manifest and work without it.
'use strict';

const vscode = require('vscode');
const { Client } = require('./client');

let client = null;
let output = null;

async function startClient(context) {
  const config = vscode.workspace.getConfiguration('l2');
  if (!config.get('enableLanguageServer', true)) {
    return;
  }
  if (!output) {
    output = vscode.window.createOutputChannel('L2 Language Server');
    context.subscriptions.push(output);
  }
  const command = config.get('serverCommand', 'l2');
  const args = config.get('serverArgs', ['lsp']);
  client = new Client({
    command,
    args,
    trace: () => vscode.workspace.getConfiguration('l2').get('trace.server', 'off'),
  }, output);
  try {
    await client.start();
  } catch (err) {
    client.dispose();
    client = null;
    vscode.window.showErrorMessage(
      `L2: could not start the language server (${[command, ...args].join(' ')}): ${err.message}. ` +
      'Set l2.serverCommand to the l2 command of your checkout or install.');
  }
}

async function stopClient() {
  if (client) {
    const running = client;
    client = null;
    await running.stop();
    running.dispose();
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
