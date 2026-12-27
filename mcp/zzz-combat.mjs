import { readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';
import pngjs from 'pngjs';
import {
  GAME, THRESHOLDS, loadProfile, parseScreenshot, patchValues, observe, gate, PROFILE_FILE,
} from './zzz-observe.mjs';

const { PNG } = pngjs;
const profileFile = PROFILE_FILE;
const actions = {
  attack: ['attack', 'attack', 'attack', 'attack', 'attack'],
  skill_attack: ['skill', 'attack', 'attack', 'attack', 'attack'],
  dodge_attack: ['dodge', 'attack', 'attack', 'attack'],
};
const MAX_ROUND_MS = 30_000;
const parse = (input) => typeof input === 'string' ? JSON.parse(input) : input;

export function saveProfile(imageFile, coords, destination) {
  const image = PNG.sync.read(readFileSync(imageFile));
  if (image.width <= image.height) throw Error('需要真正的横屏战斗截图');
  const buttons = {};
  for (const name of ['attack', 'dodge', 'skill']) {
    const { x, y, radius } = coords[name] ?? {};
    if (![x, y, radius].every(Number.isInteger) || radius < 16 || radius > 170) throw Error(`按键坐标无效: ${name}`);
    const values = patchValues(image, { x, y, radius });
    if (!values) throw Error(`战斗按键位置超出画面: ${name}`);
    const mean = values.reduce((a, b) => a + b, 0) / values.length;
    const centered = values.map((v) => v - mean);
    const norm = Math.sqrt(centered.reduce((sum, v) => sum + v * v, 0));
    if (norm <= 120) throw Error(`战斗按钮对比不足: ${name}`);
    buttons[name] = { x, y, radius, template: centered.map((v) => Math.round(1000 * v / norm)) };
  }
  writeFileSync(destination, JSON.stringify({ game: GAME, width: image.width, height: image.height, buttons }, null, 2) + '\n', { mode: 0o600 });
}

async function foreground(portal) {
  return parse(await portal('/phone_state'));
}

// 先看前台，再截图，再看一次前台。任何一步异常都只返回 unknown，不点击。
async function readObservation(portal, profile) {
  const before = await foreground(portal);
  if (before?.packageName !== GAME) {
    return observe({ image: null, profile, foreground: before?.packageName, capturedAt: Date.now(), now: Date.now() });
  }
  const capturedAt = Date.now();
  const data = await portal('/screenshot?hideOverlay=false');
  const image = parseScreenshot(data);
  const after = await foreground(portal);
  return observe({ image, profile, foreground: after?.packageName, capturedAt, now: Date.now() });
}

export async function observeScene(portal) {
  try {
    const profile = loadProfile();
    return await readObservation(portal, profile);
  } catch (error) {
    return {
      scene: 'unknown', age_ms: 0, hud_match: false,
      enemy_hp: 'unknown', progress: 'unknown', matches: null,
      error: error.message.slice(0, 240),
    };
  }
}

let running = false;
export async function runZzzCombo(portal, args) {
  if (running) throw Error('已有一段战斗动作在执行');
  if (!Object.hasOwn(actions, args.preset)) throw Error('请选择 attack、skill_attack 或 dodge_attack');
  running = true;
  let taps = 0;
  try {
    let profile;
    try { profile = loadProfile(); }
    catch { throw Error('还没有校准国服战斗按键，请打开训练场或实际战斗画面'); }

    const observation = await readObservation(portal, profile);
    const decision = gate(observation, { preset: args.preset, authorized: true });
    if (!decision.allow) {
      throw Error(`当前画面不可执行（${decision.reason}，scene=${observation.scene}，age=${observation.age_ms}ms）；没有点击。`);
    }
    if (args.preset === 'skill_attack' && observation.matches.skill < THRESHOLDS.skill) {
      throw Error(`特殊技按钮未匹配（skill=${observation.matches.skill}）；没有点击。`);
    }
    if (args.preview === true) {
      return { verified: true, preset: args.preset, taps: 0, observation, outcome: '仅核对画面，没有点击' };
    }

    const startedAt = Date.now();
    for (const name of actions[args.preset]) {
      if (Date.now() - startedAt > MAX_ROUND_MS) {
        throw Error(`达到单轮 ${MAX_ROUND_MS / 1000}s 上限；已发送 ${taps} 次点击，不自动补发`);
      }
      const current = await foreground(portal);
      if (current?.packageName !== GAME) {
        throw Error(`前台已变化，停止；已发送 ${taps} 次点击，不自动补发`);
      }
      const { x, y } = profile.buttons[name];
      await portal('/tap', { x, y });
      taps++;
      await sleep(name === 'dodge' ? 290 : 215);
    }
    return {
      verified: true, preset: args.preset, taps,
      observation_before: observation,
      outcome: '动作已发送；是否击中、战斗是否结束必须用新截图确认，不自动补发',
    };
  } finally { running = false; }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [, , imageFile, coords, destination] = process.argv;
  if (!imageFile || !coords || !destination) throw Error('Usage: node zzz-combat.mjs screenshot.png coordinates.json output.json');
  saveProfile(imageFile, JSON.parse(readFileSync(coords, 'utf8')), destination);
}
