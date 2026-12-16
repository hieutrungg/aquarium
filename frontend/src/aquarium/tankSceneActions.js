import { toTankSceneDTO } from './toTankSceneDTO.js';

export const TANK_STYLES = Object.freeze({
  nature: 'Thiên nhiên',
  iwagumi: 'Iwagumi (bố cục đá)',
  dutch: 'Hà Lan',
  biotope_amazon: 'Biotope Nam Mỹ',
  biotope_asia: 'Biotope châu Á',
  stream: 'Hệ suối',
  paludarium: 'Bán cạn',
  balcony_jar: 'Chum ban công',
  foam_box: 'Thùng xốp',
  lowtech: 'Low-tech (không CO₂)',
});

export function findFeedingTask(tasks = []) {
  return tasks.find((task) => task.type === 'feeding' && !task.done && (task._id || task.id));
}

export function canFeed(now, lastAttempt) {
  return lastAttempt == null || now - lastAttempt >= 30_000;
}

// Only an absent endpoint activates the legacy adapter; auth/server errors propagate.
export async function fetchTankScene(api, id, getTank, signal) {
  try {
    return (await api.get(`/tanks/${id}/scene`, { signal })).data;
  } catch (error) {
    if (error.response?.status !== 404) throw error;
    return toTankSceneDTO(await getTank());
  }
}

const OBJECT_ID = /^[a-f0-9]{24}$/i;
const PLANT_POSITIONS = ['foreground', 'midground', 'background', 'floating'];

// Validates a `shop:add` message from the game iframe and maps it to the existing add-item API.
// Returns null for anything malformed (the iframe is same-origin but its payload is still untrusted input).
export function toShopRequest(tankId, payload) {
  if (!payload || typeof payload !== 'object') return null;
  const { kind, id, name } = payload;
  const quantity = Number(payload.quantity ?? 1);
  if (!OBJECT_ID.test(String(id ?? '')) || !Number.isInteger(quantity) || quantity < 1 || quantity > 50) return null;
  const label = typeof name === 'string' && name.trim() ? name.trim().slice(0, 80) : 'Không tên';
  if (kind === 'fish') return { path: `/tanks/${tankId}/livestock`, body: { speciesId: id, name: label, quantity } };
  if (kind === 'plant') {
    const position = PLANT_POSITIONS.includes(payload.position) ? payload.position : 'midground';
    return { path: `/tanks/${tankId}/plants`, body: { plantId: id, name: label, quantity, position } };
  }
  return null;
}
