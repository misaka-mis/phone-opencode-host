// 只读观察：从一张 PNG 提取场景、按键匹配、时间新鲜度和错误原因。
// score 为真正的余弦相似度（-1..1），不是旧的 100 分制。
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire('/agent/.config/opencode/');
const { PNG } = require('pngjs');

export const GAME = 'com.miHoYo.Nap';
export const PROFILE_FILE = new URL('/agent/.config/opencode/zzz-cn-hud.json', 'file:');
export const THRESHOLDS = { attack: 0.75, dodge: 0.75, skill: 0.65 };
export const MAX_AGE_MS = 1500;

export function loadProfile(file = PROFILE_FILE) {
  const profile = JSON.parse(readFileSync(file, 'utf8'));
  if (profile.game !== GAME) throw new Error('校准文件不是国服绝区零');
  if (!(profile.width > profile.height)) throw new Error('校准文件不是横屏');
  if (!profile.buttons?.attack || !profile.buttons?.dodge || !profile.buttons?.skill) {
    throw new Error('校准文件缺少按键');
  }
  return profile;
}

export function patchValues(image, { x, y, radius }) {
  const values = [];
  for (let row = -6; row <= 6; row++) {
    for (let col = -6; col <= 6; col++) {
      const px = Math.round(x + col * radius / 6);
      const py = Math.round(y + row * radius / 6);
      if (px < 0 || py < 0 || px >= image.width || py >= image.height) return null;
      const offset = (py * image.width + px) * 4;
      values.push((image.data[offset] * 3 + image.data[offset + 1] * 6 + image.data[offset + 2]) / 10);
    }
  }
  return values;
}

export function cosine(values, template) {
  if (!Array.isArray(values) || !Array.isArray(template) || values.length !== template.length) return 0;
  const mean = values.reduce((a, b) => a + b, 0) / values.length;
  const centered = values.map((v) => v - mean);
  const norm = Math.sqrt(centered.reduce((s, v) => s + v * v, 0));
  const tNorm = Math.sqrt(template.reduce((s, v) => s + v * v, 0));
  if (norm < 20 || tNorm === 0) return 0; // 纯色/过暗区域不算匹配
  let dot = 0;
  for (let i = 0; i < centered.length; i++) dot += centered[i] * template[i];
  return dot / (norm * tNorm);
}

export function scoreImage(image, button) {
  return cosine(patchValues(image, button), button.template);
}

export function parseScreenshot(base64) {
  if (typeof base64 !== 'string' || !base64.startsWith('iVBOR')) throw new Error('不是 PNG base64');
  return PNG.sync.read(Buffer.from(base64, 'base64'));
}

/**
 * @returns {{scene:string, age_ms:number, hud_match:boolean, enemy_hp:string, progress:string,
 *   matches:object|null, error:string|null, width?:number, height?:number, foreground?:string}}
 */
export function observe({
  image,
  profile,
  foreground,
  capturedAt,
  now = Date.now(),
  maxAgeMs = MAX_AGE_MS,
  thresholds = THRESHOLDS,
}) {
  const ageMs = Math.max(0, Math.round(now - capturedAt));
  const base = {
    scene: 'unknown', age_ms: ageMs, hud_match: false,
    enemy_hp: 'unknown', progress: 'unknown', matches: null, skill_ready: false, error: null,
  };

  if (foreground !== GAME) {
    return { ...base, scene: 'non_target', foreground: foreground ?? null, error: 'foreground_not_game' };
  }
  if (!image || !(image.width > 0) || !(image.height > 0)) {
    return { ...base, foreground, error: 'no_image' };
  }
  if (ageMs > maxAgeMs) {
    return { ...base, scene: 'stale', foreground, width: image.width, height: image.height, error: 'screenshot_stale' };
  }
  if (image.width !== profile.width || image.height !== profile.height) {
    return {
      ...base, foreground, width: image.width, height: image.height,
      error: 'dimension_mismatch',
    };
  }

  const matches = {};
  for (const name of ['attack', 'dodge', 'skill']) {
    matches[name] = Math.round(scoreImage(image, profile.buttons[name]) * 1000) / 1000;
  }
  const hudMatch = matches.attack >= thresholds.attack && matches.dodge >= thresholds.dodge;
  const skillReady = matches.skill >= thresholds.skill;

  return {
    ...base,
    scene: hudMatch ? 'battle' : 'game_no_hud',
    hud_match: hudMatch,
    foreground,
    width: image.width,
    height: image.height,
    matches,
    skill_ready: skillReady,
    // 仅识别到 HUD 时只能判定“在战斗画面”。血量和进度未经标注样本，始终 unknown。
    error: hudMatch ? null : 'hud_not_matched',
  };
}

export function gate(observation, { preset, authorized } = {}) {
  if (!['attack', 'skill_attack', 'dodge_attack'].includes(preset)) {
    return { allow: false, reason: 'invalid_preset' };
  }
  if (authorized !== true) return { allow: false, reason: 'user_not_authorized' };
  if (observation?.scene !== 'battle' || observation?.hud_match !== true) {
    return { allow: false, reason: `scene_${observation?.scene ?? 'unknown'}` };
  }
  return { allow: true, reason: 'battle_hud_verified' };
}
