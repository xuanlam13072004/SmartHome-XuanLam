import './setup-env';
import test from 'node:test';
import assert from 'node:assert/strict';
import { deviceConcern } from '../src/modules/assistant/attention';
import { fixtureContext, loadCatalog } from './assistant/fixture';

const online = (instances: Record<string, Record<string, unknown>>) => ({
    is_online: true,
    instances: Object.fromEntries(Object.entries(instances).map(([id, reported]) => [id, { reported }])),
});

test('Ace is told what the app flags: the unlocked back door, nothing on the rest', async () => {
    const data = (await fixtureContext()).data as any;
    const byName = (name: string) => data.devices.find((device: any) => device.name.startsWith(name));
    assert.equal(byName('Cửa sau').attention, 'cửa chưa khóa');
    for (const name of ['Cửa chính', 'Mái che sân sau', 'Bếp an toàn', 'Camera cổng']) {
        assert.equal(byName(name).attention, undefined, name);
        assert.equal(byName(name).alarm, undefined, name);
    }
    const garden = byName('Tưới vườn');
    assert.equal(garden.online, false);
    assert.equal(garden.attention, undefined, 'a device that is not online is told apart (online: false)');
});

test('the same rules as the cards: door, kitchen, garden tank and camera', async () => {
    const catalog = await loadCatalog();
    const concern = (productId: string, instances: Record<string, Record<string, unknown>>) =>
        deviceConcern(catalog.getProduct(productId), online(instances));

    const door = (lock_state: unknown) => concern('prod_entrance_controller', { main_lock: { lock_state } });
    assert.deepEqual(door('unlocked'), { level: 'attention', reason: 'cửa chưa khóa' });
    assert.deepEqual(door('fault'), { level: 'attention', reason: 'khóa gặp lỗi' });
    for (const calm of ['locked', 'locking', 'unlocking', undefined]) assert.equal(door(calm), null, String(calm));

    const kitchen = (reported: Record<string, Record<string, unknown>>) => concern('prod_hazard_mitigation', reported);
    assert.deepEqual(kitchen({ kitchen_flame: { flame_detected: true }, hazard: { risk_level: 'warning' } }),
        { level: 'alarm', reason: 'phát hiện lửa' });
    assert.equal(kitchen({ hazard: { risk_level: 'emergency' } })?.level, 'alarm');
    assert.deepEqual(kitchen({ hazard: { risk_level: 'sensor_fault' } }), { level: 'attention', reason: 'cảm biến bị lỗi' });
    assert.equal(kitchen({ hazard: { risk_level: 'warning' } })?.level, 'attention');
    assert.deepEqual(kitchen({ hazard: { risk_level: 'normal' }, alarm_siren: { audible_state: 'sounding' } }),
        { level: 'attention', reason: 'còi đang kêu' });
    assert.equal(kitchen({ hazard: { risk_level: 'normal' }, alarm_siren: { audible_state: 'muted' } }), null);

    const tank = (water_availability: string) => concern('prod_irrigation_manager', { reservoir: { water_availability } });
    assert.deepEqual(tank('empty'), { level: 'attention', reason: 'bể nước tưới đã cạn' });
    assert.equal(tank('low'), null, 'the card flags only an empty tank');

    const camera = (camera_state: string) => concern('prod_security_camera', { camera: { camera_state } });
    assert.equal(camera('unavailable')?.reason, 'camera mất hình');
    assert.equal(camera('fault')?.reason, 'camera bị lỗi');
    assert.equal(camera('streaming'), null);

    assert.equal(concern('prod_roof_controller', { roof_motor: { movement: 'open' } }), null);
    assert.equal(deviceConcern(catalog.getProduct('prod_entrance_controller'),
        { is_online: false, instances: { main_lock: { reported: { lock_state: 'unlocked' } } } }), null);
});
