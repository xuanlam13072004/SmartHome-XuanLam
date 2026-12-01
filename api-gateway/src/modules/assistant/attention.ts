/**
 * Which devices need a look, by the same rules as their cards in the app
 * (smarthome_app `products/widgets/product_mini_cards.dart` and
 * `camera/widgets/security_camera_product.dart`). The home card and Ace's
 * welcome show "Có lửa · Bếp" or "Đã mở khóa · Cửa chính" from those cards;
 * Ace is told the same here, so "Nhà mình có gì cần chú ý không?" gets the
 * same answer as the card. Change both together.
 *
 * A device that is not online is left out: the app counts it apart
 * ("mất kết nối") and the model sees `online: false`.
 */

export interface DeviceConcern {
    /** 'alarm': danger now (fire, gas alarm); 'attention': worth a look. */
    level: 'alarm' | 'attention';
    /** What to tell the user, in Vietnamese. */
    reason: string;
}

/** The value of [property] on the instance of [capability], or undefined. */
function reported(product: any, shadow: any, capability: string, property: string): unknown {
    const instances = (product?.capability_instances ?? []) as Array<{ instance_id: string; capability_id: string }>;
    const instance = instances.find(item => item.capability_id === capability);
    if (!instance) return undefined;
    return shadow?.instances?.[instance.instance_id]?.reported?.[property];
}

const has = (product: any, capability: string) =>
    ((product?.capability_instances ?? []) as Array<{ capability_id: string }>).some(item => item.capability_id === capability);

/** What needs a look on this device now, or null. */
export function deviceConcern(product: any, shadow: any): DeviceConcern | null {
    if (shadow?.is_online !== true) return null;

    if (has(product, 'hazard_controller')) {
        const flame = reported(product, shadow, 'flame_detection', 'flame_detected') === true;
        const risk = reported(product, shadow, 'hazard_controller', 'risk_level');
        const siren = reported(product, shadow, 'alarm_siren', 'audible_state');
        if (flame) return { level: 'alarm', reason: 'phát hiện lửa' };
        if (risk === 'alarm' || risk === 'emergency') return { level: 'alarm', reason: 'đang báo động gas/khói/nhiệt' };
        if (risk === 'sensor_fault') return { level: 'attention', reason: 'cảm biến bị lỗi' };
        if (risk === 'warning') return { level: 'attention', reason: 'đang cảnh báo sớm (gas, khói hoặc nhiệt tăng)' };
        if (siren === 'sounding') return { level: 'attention', reason: 'còi đang kêu' };
        return null;
    }

    if (has(product, 'door_lock')) {
        const lock = reported(product, shadow, 'door_lock', 'lock_state');
        if (lock === undefined || lock === null || lock === '' || lock === 'locked') return null;
        if (lock === 'locking' || lock === 'unlocking') return null;
        if (lock === 'unlocked') return { level: 'attention', reason: 'cửa chưa khóa' };
        if (lock === 'fault') return { level: 'attention', reason: 'khóa gặp lỗi' };
        return { level: 'attention', reason: 'chưa rõ khóa đang thế nào' };
    }

    if (has(product, 'water_level_measurement')
        && reported(product, shadow, 'water_level_measurement', 'water_availability') === 'empty') {
        return { level: 'attention', reason: 'bể nước tưới đã cạn' };
    }

    if (has(product, 'camera_stream')) {
        switch (reported(product, shadow, 'camera_stream', 'camera_state')) {
            case 'unavailable': return { level: 'attention', reason: 'camera mất hình' };
            case 'offline': return { level: 'attention', reason: 'camera ngoại tuyến' };
            case 'fault': return { level: 'attention', reason: 'camera bị lỗi' };
        }
    }
    return null;
}
