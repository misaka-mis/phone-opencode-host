#!/data/data/com.termux/files/usr/bin/node
// opencode 侧 MCP：把任务派给手机上的 MiniMax Code root 网关（127.0.0.1:18790）。
// 令牌从 /agent/.config/opencode/root-gateway-token 读取，只保存在内存里。
import { readFileSync } from 'node:fs';
import http from 'node:http';
import { createInterface } from 'node:readline';

const HOST = process.env.ROOT_GATEWAY_HOST || '127.0.0.1';
const PORT = Number(process.env.ROOT_GATEWAY_PORT || 18790);
const TOKEN_PATH = process.env.ROOT_GATEWAY_TOKEN || '/agent/.config/opencode/root-gateway-token';
const MAX_TIMEOUT_S = 540;

const token = readFileSync(TOKEN_PATH, 'utf8').trim();
if (token.length < 32) throw new Error('root gateway token is missing or invalid');

function request(method, path, body, timeoutMs) {
  return new Promise((resolve, reject) => {
    const data = body === undefined ? undefined : JSON.stringify(body);
    const req = http.request({
      hostname: HOST, port: PORT, path, method, agent: false,
      headers: {
        Accept: 'application/json',
        Authorization: `Bearer ${token}`,
        ...(data ? { 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': Buffer.byteLength(data) } : {}),
      },
    }, (res) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        let packet;
        try { packet = JSON.parse(text); }
        catch { reject(new Error(`root 网关返回了非 JSON 内容（HTTP ${res.statusCode}）`)); return; }
        resolve({ status: res.statusCode, packet });
      });
    });
    req.setTimeout(timeoutMs, () => req.destroy(new Error('root 网关响应超时')));
    req.on('error', reject);
    req.end(data);
  });
}

const tools = [
  {
    name: 'rootgateway_health',
    description: '检查手机上的 MiniMax Code root 网关是否在线、是否正在执行任务。',
    inputSchema: { type: 'object', properties: {} },
  },
  {
    name: 'rootgateway_task',
    description: '把一个任务派给手机上的 MiniMax Code agent（root）执行，返回它的最终回答。手机侧一次只跑一个任务。涉及发送、支付、删除、登录凭据的操作，先向用户确认再派发。',
    inputSchema: {
      type: 'object',
      properties: {
        prompt: { type: 'string', minLength: 1, maxLength: 4000, description: '交给手机 root agent 的任务描述' },
        timeout: { type: 'integer', minimum: 10, maximum: MAX_TIMEOUT_S, description: '任务超时秒数，默认 300' },
        continue: { type: 'boolean', description: 'true 时续接手机上一次的会话' },
      },
      required: ['prompt'],
    },
  },
];

async function run(name, args = {}) {
  if (name === 'rootgateway_health') {
    const { packet } = await request('GET', '/health', undefined, 15000);
    return JSON.stringify(packet);
  }
  if (name === 'rootgateway_task') {
    const prompt = String(args.prompt ?? '').trim();
    if (!prompt) throw new Error('prompt 不能为空');
    const timeout = Math.min(MAX_TIMEOUT_S, Math.max(10, Number(args.timeout) || 300));
    const { status, packet } = await request('POST', '/task', { prompt, timeout, continue: args.continue === true }, (timeout + 60) * 1000);
    if (status === 409) throw new Error('root 网关正忙（另一个任务在跑），稍后再试');
    if (status !== 200 || packet.status !== 'success') {
      throw new Error(`root 网关任务失败（HTTP ${status}）：${JSON.stringify(packet).slice(0, 600)}`);
    }
    const result = packet.result;
    if (result && typeof result === 'object' && typeof result.output === 'string') return result.output;
    return typeof result === 'string' ? result : JSON.stringify(result);
  }
  throw new Error('未知工具：' + name);
}

function send(id, body) {
  process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, ...body }) + '\n');
}

for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
  let msg;
  try { msg = JSON.parse(line.replace(/^\uFEFF/, '').trim()); }
  catch { send(null, { error: { code: -32700, message: 'Parse error' } }); continue; }
  if (!Object.hasOwn(msg, 'id')) continue;
  const { id, method, params = {} } = msg;
  switch (method) {
    case 'initialize':
      send(id, {
        result: {
          protocolVersion: ['2024-11-05', '2025-03-26', '2025-06-18', '2025-11-25'].includes(params.protocolVersion) ? params.protocolVersion : '2025-11-25',
          capabilities: { tools: {} },
          serverInfo: { name: 'root-gateway', version: '1.0.0' },
          instructions: 'rootgateway_task 把任务派给手机上的 MiniMax Code root agent。',
        },
      });
      break;
    case 'ping': send(id, { result: {} }); break;
    case 'tools/list': send(id, { result: { tools } }); break;
    case 'tools/call':
      try {
        const result = await run(params.name, params.arguments ?? {});
        send(id, { result: { content: [{ type: 'text', text: result }] } });
      } catch (error) {
        send(id, { result: { isError: true, content: [{ type: 'text', text: String(error.message).slice(0, 800) }] } });
      }
      break;
    default: send(id, { error: { code: -32601, message: 'Method not found' } });
  }
}
