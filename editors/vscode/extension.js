// L2 for VS Code: starts the L2 language server (`l2 lsp`) for .sl files
// with the client in client.js, and the debugger (`l2 db --dap`), which VS
// Code itself talks to.  Highlighting, indentation and snippets come
// from the manifest and work without it.
'use strict';

const fs = require('fs');
const path = require('path');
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

// What F5 starts: with no launch.json, the file in the editor.
function resolveDebugConfiguration(folder, config) {
  if (!config.type && !config.request && !config.name) {
    const editor = vscode.window.activeTextEditor;
    if (!editor || editor.document.languageId !== 'l2') {
      return config;
    }
    Object.assign(config, { type: 'l2', request: 'launch', name: 'L2: this file', program: editor.document.fileName });
  }
  if (config.request === 'launch' && !config.cwd) {
    if (folder) {
      config.cwd = folder.uri.fsPath;
    } else if (config.program && path.isAbsolute(config.program)) {
      config.cwd = path.dirname(config.program);
    }
  }
  return config;
}

// A process of the user's, picked from a list: its id.
async function pickProcess() {
  const items = [];
  for (const pid of fs.readdirSync('/proc').filter((name) => /^\d+$/.test(name))) {
    try {
      if (fs.statSync(`/proc/${pid}`).uid !== process.getuid()) {
        continue;
      }
      const line = fs.readFileSync(`/proc/${pid}/cmdline`, 'utf8').split('\0').join(' ').trim();
      if (line) {
        items.push({ label: path.basename(line.split(' ')[0]), description: pid, detail: line });
      }
    } catch (err) {
      // (it ended meanwhile)
    }
  }
  items.sort((a, b) => Number(b.description) - Number(a.description));
  const item = await vscode.window.showQuickPick(items, {
    placeHolder: 'The program to debug', matchOnDescription: true, matchOnDetail: true,
  });
  return item && item.description;
}

async function activate(context) {
  context.subscriptions.push(
    vscode.debug.registerDebugConfigurationProvider('l2', { resolveDebugConfiguration }),
    vscode.debug.registerDebugAdapterDescriptorFactory('l2', {
      createDebugAdapterDescriptor() {
        const command = vscode.workspace.getConfiguration('l2').get('serverCommand', 'l2');
        return new vscode.DebugAdapterExecutable(command, ['db', '--dap']);
      },
    }),
    vscode.commands.registerCommand('l2.pickProcess', pickProcess),
    vscode.commands.registerCommand('l2.restartServer', async () => {
      await stopClient();
      await startClient(context);
    }),
    // (the server compiles the document with -O3 --opt-notes, and has its hints asked for again)
    vscode.commands.registerCommand('l2.showOptimizer', async () => {
      const editor = vscode.window.activeTextEditor;
      if (client && editor && editor.document.languageId === 'l2') {
        await client.request('workspace/executeCommand',
          { command: 'l2.optimizer', arguments: [editor.document.uri.toString()] });
      }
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
