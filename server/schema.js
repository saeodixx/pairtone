// 서버가 받아 주는 보정 항목. 앱의 app/lib/edits.dart와 같아야 한다.
const MIN = {
  exposure: -100, contrast: -100, highlights: -100, shadows: -100,
  temp: -100, tint: -100, vibrance: -100, saturation: -100,
  sharpen: 0, fade: 0, vignette: -100,
  // 피부
  smooth: 0, spot: 0, tone: 0, dark: 0, red: 0, oil: 0, fold: 0,
  // 얼굴 모양
  small: -100, slim: -100, jaw: -100, cheek: -100, temple: -100, forehead: -100, chin: -100,
  eye: -100, etall: -100, ewide: -100, gap: -100, inner: -100, tail: -100, iris: -100, aegyo: 0, clear: 0,
  bup: -100, bgap: -100, btail: -100,
  nose: -100, bridge: -100, tip: -100, nlen: -100,
  mouth: -100, philtrum: -100, smile: -100, full: -100, teeth: 0,
  // 메이크업
  lip: 0, blush: 0, brow: 0, lid: 0, liner: 0, contour: 0, glow: 0,
};
export const ADJUST_KEYS = Object.keys(MIN);
export const FILTERS = ['none', 'clear', 'peach', 'film', 'dusk', 'sea', 'matte', 'vivid', 'mono'];
export const AIS = ['none', 'all', 'skin', 'light', 'color', 'hair', 'sharp'];
export const FACE_NUMBERS = 266; // 얼굴 윤곽점 133개의 x, y

// 터치 보정은 한 획이 한 항목이다. 그래야 둘이 동시에 그어도 서로 지우지 않는다. false는 지운 획.
export const TOUCH = /^t_[a-z0-9]{12}$/;
export const MAX_TOUCHES = 300;
const TOOLS = ['push', 'heal', 'soft', 'light', 'shade', 'white', 'matte', 'crisp', 'erase', 'back'];
const MAX_POINTS = 64;

// 친구에게 보내는 이모지. 앱의 reacts와 같아야 한다.
export const REACTS = ['😱', '🤮', '🤣', '🤨', '😭', '🫠'];

export const FULL_CROP = { x: 0, y: 0, w: 1, h: 1 };
export const defaults = () => ({
  ...Object.fromEntries(ADJUST_KEYS.map(k => [k, 0])),
  filter: 'none', filterAmt: 100, ai: 'none', aiAmt: 80,
  geo: { rot: 0, fh: false, fv: false, angle: 0, crop: { ...FULL_CROP } },
});

const num = (v, lo, hi) => (typeof v === 'number' && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : undefined);
const whole = (v, lo, hi) => { const n = num(v, lo, hi); return n === undefined ? n : Math.round(n); };

export const cleanFace = f => (Array.isArray(f) && f.length === FACE_NUMBERS && f.every(v => num(v, -1, 2) === v) ? f : undefined);

function cleanTouch(v) {
  if (v === false) return v;
  if (!v || typeof v !== 'object' || !TOOLS.includes(v.k)) return undefined;
  const r = num(v.r, 0.002, 0.4), s = whole(v.s, 1, 100), list = (l, lo, hi) => Array.isArray(l) && l.every(n => num(n, lo, hi) === n);
  if (r === undefined || s === undefined || !list(v.p, -1, 2) || v.p.length < 2 || v.p.length % 2 || v.p.length > MAX_POINTS * 2) return undefined;
  if (v.k !== 'heal') return { k: v.k, r, s, p: v.p };
  return list(v.o, -1, 2) && v.o.length === 3 ? { k: v.k, r, s, p: v.p, o: v.o } : undefined;
}

// 잘못된 값이면 undefined
export function clean(key, v) {
  if (TOUCH.test(key)) return cleanTouch(v);
  if (ADJUST_KEYS.includes(key)) return whole(v, MIN[key], 100);
  if (key === 'filterAmt' || key === 'aiAmt') return whole(v, 0, 100);
  if (key === 'filter') return FILTERS.includes(v) ? v : undefined;
  if (key === 'ai') return AIS.includes(v) ? v : undefined;
  if (key === 'geo') {
    if (!v || typeof v !== 'object' || !v.crop || ![0, 1, 2, 3].includes(v.rot)) return undefined;
    const angle = num(v.angle, -45, 45), w = num(v.crop.w, 0.02, 1), h = num(v.crop.h, 0.02, 1);
    if ([angle, w, h].includes(undefined)) return undefined;
    const x = num(v.crop.x, 0, 1 - w), y = num(v.crop.y, 0, 1 - h);
    if (x === undefined || y === undefined) return undefined;
    return { rot: v.rot, fh: !!v.fh, fv: !!v.fv, angle, crop: { x, y, w, h } };
  }
  return undefined;
}
