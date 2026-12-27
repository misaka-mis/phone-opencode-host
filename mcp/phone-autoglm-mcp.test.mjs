import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const serverPath = path.join(here, 'phone-autoglm-mcp.mjs');
const expectedToken = readFileSync('/agent/.config/opencode/autoglm-token', 'utf8').trim();

let bridge;
let child;
let lines;
const requests = [];

const defaultScreen = {
  phone_state: { packageName: 'com.test.app', activityName: 'MainActivity', currentApp: 'Test', keyboardVisible: false },
  a11y_tree: {
    index: 0,
    className: 'android.widget.FrameLayout',
    bounds: [0, 0, 1080, 2400],
    children: [
      { index: 1, className: 'android.widget.Button', bounds: [100, 200, 300, 400], text: 'OK', resourceId: 'com.test:id/ok' },
    ],
  },
};
const changedScreen = {
  phone_state: { packageName: 'com.test.app', activityName: 'OtherActivity', currentApp: 'Test', keyboardVisible: false },
  a11y_tree: defaultScreen.a11y_tree,
};

let clipboardValue = 'clipboard text';
let clipboardError = null;
const statePlan = [];

function respond(res, body) {
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ status: 'success', result: body }));
}

function respondError(res, message) {
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ status: 'error', error: message }));
}

before(async () => {
  bridge = http.createServer((req, res) => {
    let raw = '';
    req.on('data', (chunk) => { raw += chunk; });
    req.on('end', () => {
      let body;
      try { body = raw ? JSON.parse(raw) : undefined; } catch { body = raw; }
      requests.push({ method: req.method, url: req.url, body, authorization: req.headers.authorization });
      if (req.headers.authorization !== `Bearer ${expectedToken}`) {
        res.writeHead(401, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ status: 'error', error: 'unauthorized' }));
        return;
      }
      if (req.url.startsWith('/tap')) return respond(res, 'OK');
      if (req.url.startsWith('/long_press')) return respond(res, 'OK');
      if (req.url.startsWith('/global')) return respond(res, 'OK');
      if (req.url.startsWith('/keyboard/input')) return respond(res, 'OK');
      if (req.url.startsWith('/clipboard/set')) return respond(res, 'OK');
      if (req.url.startsWith('/execute')) return respond(res, '{"success":true,"message":"done"}');
      if (req.url.startsWith('/clipboard/get')) {
        if (clipboardError) return respondError(res, clipboardError);
        return respond(res, clipboardValue);
      }
      if (req.url.startsWith('/state')) {
        const next = statePlan.length ? statePlan.shift() : defaultScreen;
        return respond(res, {
          phone_state: JSON.stringify(next.phone_state),
          a11y_tree: JSON.stringify(next.a11y_tree),
        });
      }
      if (req.url.startsWith('/screenshot')) return respond(res, 'iVBORw0KGgo=');
      if (req.url.startsWith('/packages')) return respond(res, JSON.stringify([{ label: 'Test', packageName: 'com.test.app' }]));
      return respond(res, 'OK');
    });
  });
  await new Promise((resolve) => bridge.listen(0, '127.0.0.1', resolve));
  const port = bridge.address().port;
  child = spawn(process.execPath, [serverPath], {
    env: { ...process.env, PHONE_AUTOGLM_PORT: String(port) },
    stdio: ['pipe', 'pipe', 'inherit'],
  });
  lines = createInterface({ input: child.stdout, crlfDelay: Infinity });
  lines.on('line', (line) => {
    const message = JSON.parse(line);
    const resolve = pending.get(message.id);
    if (resolve) {
      pending.delete(message.id);
      resolve(message);
    }
  });
});

after(() => {
  child?.kill();
  bridge?.close();
});

const pending = new Map();
let nextId = 1;

function rpc(method, params) {
  const id = nextId++;
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n');
  return new Promise((resolve, reject) => {
    pending.set(id, resolve);
    setTimeout(() => {
      if (pending.delete(id)) reject(new Error(`timeout: ${method}`));
    }, 5000);
  });
}

function textOf(response) {
  return response.result.content[0].text;
}

function countRequests(prefix) {
  return requests.filter((r) => r.url.startsWith(prefix)).length;
}

test('新工具已注册', async () => {
  await rpc('initialize', { protocolVersion: '2025-11-25', capabilities: {}, clientInfo: { name: 'test', version: '1' } });
  const response = await rpc('tools/list', {});
  const tools = response.result.tools;
  const names = tools.map((tool) => tool.name);
  assert.ok(names.includes('double_tap'), '缺少 double_tap');
  assert.ok(names.includes('key'), '缺少 key');
  assert.ok(names.includes('clipboard_get'), '缺少 clipboard_get');
  assert.ok(names.includes('clipboard_set'), '缺少 clipboard_set');
  assert.ok(names.includes('long_press'), '缺少 long_press');
  assert.ok(names.includes('autoglm_action'), '缺少 autoglm_action');
  const get = tools.find((tool) => tool.name === 'clipboard_get');
  assert.ok(get.inputSchema.properties.confirm, 'clipboard_get 缺少 confirm');
  assert.ok(get.inputSchema.properties.reason, 'clipboard_get 缺少 reason');
});

test('请求携带 OpenAutoGLM Token', async () => {
  const before = requests.length;
  await rpc('tools/call', { name: 'tap', arguments: { x: 11, y: 22 } });
  const sent = requests.slice(before).at(-1);
  assert.equal(sent.authorization, `Bearer ${expectedToken}`);
});

test('tap 坐标只发送一次点击（重构无回归）', async () => {
  const before = countRequests('/tap');
  await rpc('tools/call', { name: 'tap', arguments: { x: 10, y: 20 } });
  const taps = requests.filter((r) => r.url.startsWith('/tap'));
  assert.equal(taps.length - before, 1);
  assert.deepEqual(taps.at(-1).body, { x: 10, y: 20 });
});

test('double_tap 坐标路径发送两次点击', async () => {
  const before = countRequests('/tap');
  await rpc('tools/call', { name: 'double_tap', arguments: { x: 120, y: 340 } });
  const taps = requests.filter((r) => r.url.startsWith('/tap'));
  assert.equal(taps.length - before, 2);
  for (const tap of taps.slice(-2)) assert.deepEqual(tap.body, { x: 120, y: 340 });
});

test('double_tap 元素路径点击后重新校验并完成两次点击', async () => {
  await rpc('tools/call', { name: 'screen', arguments: {} });
  const before = countRequests('/tap');
  const response = await rpc('tools/call', { name: 'double_tap', arguments: { index: 1 } });
  assert.equal(response.result.isError, undefined);
  const taps = requests.filter((r) => r.url.startsWith('/tap'));
  assert.equal(taps.length - before, 2);
  for (const tap of taps.slice(-2)) assert.deepEqual(tap.body, { x: 200, y: 300 });
});

test('double_tap 元素路径界面跳变时中止第二次点击', async () => {
  await rpc('tools/call', { name: 'screen', arguments: {} });
  statePlan.push(defaultScreen, changedScreen);
  const before = countRequests('/tap');
  const response = await rpc('tools/call', { name: 'double_tap', arguments: { index: 1 } });
  assert.equal(response.result.isError, true);
  assert.match(textOf(response), /第二次点击已中止|界面已变化/);
  assert.equal(countRequests('/tap') - before, 1, '界面跳变后不应再发第二次点击');
});

test('long_press 坐标路径发送一次长按', async () => {
  const before = countRequests('/long_press');
  const response = await rpc('tools/call', { name: 'long_press', arguments: { x: 300, y: 400 } });
  assert.equal(response.result.isError, undefined);
  assert.equal(countRequests('/long_press') - before, 1);
  const sent = requests.filter((r) => r.url.startsWith('/long_press')).at(-1);
  assert.deepEqual(sent.body, { x: 300, y: 400 });
});

test('long_press 元素路径使用最近读屏坐标', async () => {
  await rpc('tools/call', { name: 'screen', arguments: {} });
  const before = countRequests('/long_press');
  const response = await rpc('tools/call', { name: 'long_press', arguments: { index: 1 } });
  assert.equal(response.result.isError, undefined);
  assert.equal(countRequests('/long_press') - before, 1);
  const sent = requests.filter((r) => r.url.startsWith('/long_press')).at(-1);
  assert.deepEqual(sent.body, { x: 200, y: 300 });
});

test('autoglm_action 转发原始动作 JSON', async () => {
  const action = '{"_metadata":"do","action":"Back"}';
  const response = await rpc('tools/call', { name: 'autoglm_action', arguments: { action_json: action } });
  assert.equal(textOf(response), '{"success":true,"message":"done"}');
  const sent = requests.filter((r) => r.url.startsWith('/execute')).at(-1);
  assert.deepEqual(sent.body, { action_json: action });
});

test('key 把 recents 映射为全局动作 3', async () => {
  await rpc('tools/call', { name: 'key', arguments: { name: 'recents' } });
  const global = requests.filter((r) => r.url.startsWith('/global')).at(-1);
  assert.deepEqual(global.body, { action: 3 });
});

test('key 把 notifications 映射为全局动作 4', async () => {
  await rpc('tools/call', { name: 'key', arguments: { name: 'notifications' } });
  const global = requests.filter((r) => r.url.startsWith('/global')).at(-1);
  assert.deepEqual(global.body, { action: 4 });
});

test('key quicksettings 无确认时拒绝且不发请求', async () => {
  const before = countRequests('/global');
  const response = await rpc('tools/call', { name: 'key', arguments: { name: 'quicksettings' } });
  assert.equal(response.result.isError, true);
  assert.match(textOf(response), /confirm|确认/);
  assert.equal(countRequests('/global'), before);
});

test('key quicksettings 带确认时映射为全局动作 5', async () => {
  await rpc('tools/call', { name: 'key', arguments: { name: 'quicksettings', confirm: true, reason: '测试确认门禁' } });
  const global = requests.filter((r) => r.url.startsWith('/global')).at(-1);
  assert.deepEqual(global.body, { action: 5 });
});

test('key 拒绝原型链键名 __proto__', async () => {
  const before = countRequests('/global');
  const response = await rpc('tools/call', { name: 'key', arguments: { name: '__proto__' } });
  assert.equal(response.result.isError, true);
  assert.equal(countRequests('/global'), before);
});

test('clipboard_set 转发 ASCII 文本', async () => {
  await rpc('tools/call', { name: 'clipboard_set', arguments: { text: 'hello' } });
  const call = requests.filter((r) => r.url.startsWith('/clipboard/set')).at(-1);
  assert.ok(call);
  assert.equal(call.body.text, 'hello');
});

test('clipboard_set 非 ASCII 文本走 base64', async () => {
  await rpc('tools/call', { name: 'clipboard_set', arguments: { text: '测试中文' } });
  const call = requests.filter((r) => r.url.startsWith('/clipboard/set')).at(-1);
  assert.deepEqual(call.body, { text_base64: Buffer.from('测试中文').toString('base64') });
});

test('clipboard_set 允许空字符串用于清空', async () => {
  await rpc('tools/call', { name: 'clipboard_set', arguments: { text: '' } });
  const call = requests.filter((r) => r.url.startsWith('/clipboard/set')).at(-1);
  assert.deepEqual(call.body, { text: '' });
});

test('clipboard_get 无确认时拒绝且不发请求', async () => {
  const before = countRequests('/clipboard/get');
  const response = await rpc('tools/call', { name: 'clipboard_get', arguments: {} });
  assert.equal(response.result.isError, true);
  assert.match(textOf(response), /confirm|确认/);
  assert.equal(countRequests('/clipboard/get'), before);
});

test('clipboard_get 原样返回文本', async () => {
  clipboardValue = '{"a":1}';
  const response = await rpc('tools/call', { name: 'clipboard_get', arguments: { confirm: true, reason: '测试' } });
  assert.equal(textOf(response), '{"a":1}');
});

test('clipboard_get 空剪贴板返回空字符串而不是报错', async () => {
  clipboardError = 'Clipboard is empty or access was denied';
  const response = await rpc('tools/call', { name: 'clipboard_get', arguments: { confirm: true, reason: '测试' } });
  assert.equal(response.result.isError, undefined);
  assert.equal(textOf(response), '');
  clipboardError = null;
});

test('screenshot 返回图片内容块', async () => {
  const response = await rpc('tools/call', { name: 'screenshot', arguments: {} });
  assert.equal(response.result.content[0].type, 'image');
  assert.equal(response.result.content[0].data, 'iVBORw0KGgo=');
  assert.equal(response.result.content[0].mimeType, 'image/png');
});

test('find_app 与 open_app 使用新桥接接口', async () => {
  const found = await rpc('tools/call', { name: 'find_app', arguments: { query: 'test' } });
  assert.match(textOf(found), /com\.test\.app/);
  const opened = await rpc('tools/call', { name: 'open_app', arguments: { package_name: 'com.test.app' } });
  assert.equal(opened.result.isError, undefined);
  const sent = requests.filter((r) => r.url.startsWith('/app')).at(-1);
  assert.deepEqual(sent.body, { package: 'com.test.app' });
});

function expectStartupFailure(value) {
  return new Promise((resolve, reject) => {
    const proc = spawn(process.execPath, [serverPath], {
      env: { ...process.env, PHONE_AUTOGLM_PORT: value },
      stdio: ['ignore', 'ignore', 'pipe'],
    });
    let stderr = '';
    proc.stderr.on('data', (chunk) => { stderr += chunk; });
    proc.on('error', reject);
    proc.on('close', (code) => resolve({ code, stderr }));
    setTimeout(() => {
      proc.kill();
      reject(new Error('启动失败测试超时'));
    }, 5000).unref();
  });
}

test('PHONE_AUTOGLM_PORT 非数字时 fail-closed', async () => {
  const { code, stderr } = await expectStartupFailure('abc');
  assert.notEqual(code, 0);
  assert.match(stderr, /PHONE_AUTOGLM_PORT/);
});

test('PHONE_AUTOGLM_PORT 越界时 fail-closed', async () => {
  const { code, stderr } = await expectStartupFailure('70000');
  assert.notEqual(code, 0);
  assert.match(stderr, /PHONE_AUTOGLM_PORT/);
});
