import crypto from 'crypto';
import type { Pool, PoolClient } from 'pg';

type DeviceRow = {
    id: string;
    owner_id: string;
    mac: string;
    name: string;
    product_id: string;
    catalog_revision: number;
    firmware_version: string | null;
    network_id: string | null;
    join_rank: string | number | null;
    is_active: boolean;
    created_at: Date;
    updated_at: Date;
};

type NetworkRow = {
    id: string;
    owner_id: string;
    network_fingerprint: string;
    active_hub_device_id: string | null;
    topology_epoch: string | number;
    next_join_rank: string | number;
    topology_state: 'stable' | 'degraded_direct' | 'electing' | 'empty';
};

export type TopologyMember = {
    device_id: string;
    mac: string;
    join_rank: number;
    role: 'hub' | 'node';
};

export type TopologySnapshot = {
    network_id: string;
    owner_id: string;
    /** Opaque; kept in caches so a device's report can be compared without the database. */
    network_fingerprint: string;
    active_hub_device_id: string | null;
    active_hub_mac: string | null;
    topology_epoch: number;
    topology_state: NetworkRow['topology_state'];
    members: TopologyMember[];
};

type TopologyChange = {
    /** `move`: the device left this network for the one it reported, or joined it so. */
    type: 'claim' | 'unpair' | 'move' | 'hub_failure' | 'hub_ack';
    device_id: string;
    mac: string;
    hub_changed: boolean;
};

function toSafeInteger(value: string | number, field: string) {
    const parsed = Number(value);
    if (!Number.isSafeInteger(parsed)) {
        throw new Error(`Topology field '${field}' exceeds the safe integer range`);
    }
    return parsed;
}

/**
 * Whether devices of [product] relay through one another (Hub–Node). A
 * Product without it (a camera) always gets a network of its own: it is never
 * the Hub of other devices and never relays (camera-contract section 2).
 */
export function supportsHubNode(
    product: { connectivity_profiles?: readonly string[] } | null | undefined
) {
    return Boolean(product?.connectivity_profiles?.includes('hub_node'));
}

export function resolveNetworkFingerprint(
    networkFingerprint: string | undefined,
    mac: string
) {
    if (networkFingerprint) {
        return networkFingerprint.trim().toLowerCase();
    }

    // A device that has not reported its local network yet gets a network of
    // its own and moves when it reports one (moveTopologyMembership). Never
    // group devices by account (one owner may have several houses, and a Hub
    // only reaches Nodes on its own local network) and never persist Wi-Fi
    // credentials, SSID or raw modem identifiers.
    return crypto
        .createHash('sha256')
        .update(`isolated-network:${mac}`)
        .digest('hex');
}

async function lockOrCreateNetwork(
    client: PoolClient,
    ownerId: string,
    networkFingerprint: string
) {
    await client.query(
        `INSERT INTO device_networks
            (owner_id, network_fingerprint, topology_state)
         VALUES ($1, $2, 'electing')
         ON CONFLICT (owner_id, network_fingerprint) DO NOTHING`,
        [ownerId, networkFingerprint]
    );

    const result = await client.query<NetworkRow>(
        `SELECT id, owner_id, network_fingerprint, active_hub_device_id,
                topology_epoch, next_join_rank, topology_state
         FROM device_networks
         WHERE owner_id = $1 AND network_fingerprint = $2
         FOR UPDATE`,
        [ownerId, networkFingerprint]
    );
    if (result.rows.length !== 1) {
        throw new Error('Unable to lock the device network');
    }
    return result.rows[0];
}

async function loadTopologySnapshot(
    client: PoolClient,
    networkId: string
): Promise<TopologySnapshot> {
    const networkResult = await client.query<NetworkRow & { active_hub_mac: string | null }>(
        `SELECT n.id, n.owner_id, n.network_fingerprint, n.active_hub_device_id,
                n.topology_epoch, n.topology_state,
                hub.mac AS active_hub_mac
         FROM device_networks AS n
         LEFT JOIN device_metadata AS hub
           ON hub.id = n.active_hub_device_id
          AND hub.network_id = n.id
         WHERE n.id = $1`,
        [networkId]
    );
    if (networkResult.rows.length !== 1) {
        throw new Error('Device network disappeared during topology transaction');
    }

    const network = networkResult.rows[0];
    const membersResult = await client.query<{
        id: string;
        mac: string;
        join_rank: string | number;
    }>(
        `SELECT id, mac, join_rank
         FROM device_metadata
         WHERE network_id = $1
         ORDER BY join_rank ASC, id ASC`,
        [networkId]
    );

    return {
        network_id: network.id,
        owner_id: network.owner_id,
        network_fingerprint: network.network_fingerprint,
        active_hub_device_id: network.active_hub_device_id,
        active_hub_mac: network.active_hub_mac,
        topology_epoch: toSafeInteger(network.topology_epoch, 'topology_epoch'),
        topology_state: network.topology_state,
        members: membersResult.rows.map((member) => ({
            device_id: member.id,
            mac: member.mac,
            join_rank: toSafeInteger(member.join_rank, 'join_rank'),
            role: member.id === network.active_hub_device_id ? 'hub' : 'node',
        })),
    };
}

async function recordTopologyEvent(
    client: PoolClient,
    snapshot: TopologySnapshot,
    eventType: 'membership_changed' | 'hub_election_started' | 'hub_changed' | 'network_stable' | 'network_empty',
    reason: string,
    change: TopologyChange
) {
    const payload = {
        schema_version: 2,
        reason,
        network_id: snapshot.network_id,
        owner_id: snapshot.owner_id,
        network_fingerprint: snapshot.network_fingerprint,
        active_hub_device_id: snapshot.active_hub_device_id,
        active_hub_mac: snapshot.active_hub_mac,
        topology_epoch: snapshot.topology_epoch,
        topology_state: snapshot.topology_state,
        members: snapshot.members,
        change,
    };

    const result = await client.query<{ id: string }>(
        `INSERT INTO topology_outbox
            (network_id, topology_epoch, event_type, payload)
         VALUES ($1, $2, $3, $4::jsonb)
         RETURNING id`,
        [
            snapshot.network_id,
            snapshot.topology_epoch,
            eventType,
            JSON.stringify(payload),
        ]
    );
    return Number(result.rows[0].id);
}

export async function claimTopologyMembership(
    client: PoolClient,
    input: {
        ownerId: string;
        mac: string;
        name: string;
        productId: string;
        catalogRevision: number;
        networkFingerprint: string;
    }
) {
    const network = await lockOrCreateNetwork(
        client,
        input.ownerId,
        input.networkFingerprint
    );
    const joinRank = toSafeInteger(network.next_join_rank, 'next_join_rank');
    const existingMemberResult = await client.query<{ has_members: boolean }>(
        `SELECT EXISTS (
             SELECT 1 FROM device_metadata WHERE network_id = $1
         ) AS has_members`,
        [network.id]
    );
    const shouldAssignNewDeviceAsHub = (
        network.active_hub_device_id === null
        && !existingMemberResult.rows[0].has_members
    );

    const insertResult = await client.query<DeviceRow>(
        `INSERT INTO device_metadata
            (owner_id, mac, name, product_id, catalog_revision, network_id,
             join_rank, is_active)
         VALUES ($1, $2, $3, $4, $5, $6, $7, true)
         RETURNING id, owner_id, mac, name, product_id, catalog_revision,
                   firmware_version, network_id, join_rank, is_active,
                   created_at, updated_at`,
        [
            input.ownerId,
            input.mac,
            input.name,
            input.productId,
            input.catalogRevision,
            network.id,
            joinRank,
        ]
    );
    const device = insertResult.rows[0];
    const hubChanged = shouldAssignNewDeviceAsHub;

    await client.query(
        `INSERT INTO device_memberships
            (device_id, account_id, role, status, granted_by)
         VALUES ($1, $2, 'owner', 'active', $2)`,
        [device.id, input.ownerId]
    );

    await client.query(
        `UPDATE device_networks
         SET active_hub_device_id = CASE
                 WHEN $3::boolean THEN $2
                 ELSE active_hub_device_id
             END,
             topology_epoch = topology_epoch + 1,
             next_join_rank = next_join_rank + 1,
             topology_state = CASE
                 WHEN $3::boolean THEN 'stable'
                 ELSE topology_state
             END,
             updated_at = NOW()
         WHERE id = $1`,
        [network.id, device.id, shouldAssignNewDeviceAsHub]
    );

    const topology = await loadTopologySnapshot(client, network.id);
    const topologyOutboxId = await recordTopologyEvent(client, topology, 'membership_changed', 'device_claimed', {
        type: 'claim',
        device_id: device.id,
        mac: device.mac,
        hub_changed: hubChanged,
    });

    return {
        device: {
            ...device,
            join_rank: joinRank,
        },
        topology,
        topologyOutboxId,
    };
}

export async function removeTopologyMembership(
    client: PoolClient,
    ownerId: string,
    mac: string
) {
    const deviceResult = await client.query<DeviceRow>(
        `SELECT id, owner_id, mac, name, product_id, catalog_revision,
                firmware_version, network_id, join_rank, is_active,
                created_at, updated_at
         FROM device_metadata
         WHERE owner_id = $1 AND mac = $2
         FOR UPDATE`,
        [ownerId, mac]
    );
    if (deviceResult.rows.length === 0) {
        return null;
    }

    const device = deviceResult.rows[0];
    if (device.network_id === null) {
        await client.query('DELETE FROM device_metadata WHERE id = $1', [device.id]);
        return { device, topology: null, hubChanged: false, topologyOutboxId: null };
    }

    const networkResult = await client.query<NetworkRow>(
        `SELECT id, owner_id, network_fingerprint, active_hub_device_id,
                topology_epoch, next_join_rank, topology_state
         FROM device_networks
         WHERE id = $1 AND owner_id = $2
         FOR UPDATE`,
        [device.network_id, ownerId]
    );
    if (networkResult.rows.length !== 1) {
        throw new Error('Device network ownership is inconsistent');
    }
    const network = networkResult.rows[0];

    await client.query('DELETE FROM device_metadata WHERE id = $1', [device.id]);

    const successorResult = await client.query<{ id: string }>(
        `SELECT id
         FROM device_metadata
         WHERE network_id = $1
         ORDER BY join_rank ASC, id ASC
         LIMIT 1`,
        [network.id]
    );
    const successorId = successorResult.rows[0]?.id ?? null;
    const networkIsEmpty = successorId === null;
    const removedActiveHub = network.active_hub_device_id === device.id;
    const hubWasMissing = network.active_hub_device_id === null;
    const hubChanged = removedActiveHub || hubWasMissing;
    const nextHubDeviceId = hubChanged
        ? successorId
        : network.active_hub_device_id;

    await client.query(
        `UPDATE device_networks
         SET active_hub_device_id = $2,
             topology_epoch = topology_epoch + 1,
             topology_state = CASE
                 WHEN $3::boolean THEN 'empty'
                 WHEN $4::boolean THEN 'electing'
                 ELSE topology_state
             END,
             updated_at = NOW()
         WHERE id = $1`,
        [network.id, nextHubDeviceId, networkIsEmpty, hubChanged]
    );

    const topology = await loadTopologySnapshot(client, network.id);
    const reason = networkIsEmpty
        ? 'network_emptied'
        : removedActiveHub
            ? 'hub_unpaired'
            : 'device_unpaired';
    const topologyOutboxId = await recordTopologyEvent(
        client,
        topology,
        networkIsEmpty ? 'network_empty' : 'membership_changed',
        reason,
        {
        type: 'unpair',
        device_id: device.id,
        mac: device.mac,
        hub_changed: hubChanged,
        }
    );

    return { device, topology, hubChanged, topologyOutboxId };
}

/**
 * Moves a claimed device into the owner's network for the local network it
 * reports (the device knows where it is): claimed before it was switched on,
 * or taken to another house. Like an unpair for the network it leaves (the
 * next member becomes Hub, or the network empties) and like a claim for the
 * one it joins (Hub when that network has nobody). Both get a new epoch and
 * an outbox event. Returns null when the device is gone or already there.
 */
export async function moveTopologyMembership(
    client: PoolClient,
    input: {
        ownerId: string;
        mac: string;
        networkFingerprint: string;
    }
) {
    const deviceResult = await client.query<DeviceRow>(
        `SELECT id, owner_id, mac, name, product_id, catalog_revision,
                firmware_version, network_id, join_rank, is_active,
                created_at, updated_at
         FROM device_metadata
         WHERE owner_id = $1 AND mac = $2
         FOR UPDATE`,
        [input.ownerId, input.mac]
    );
    if (deviceResult.rows.length === 0) return null;
    const device = deviceResult.rows[0];

    await client.query(
        `INSERT INTO device_networks
            (owner_id, network_fingerprint, topology_state)
         VALUES ($1, $2, 'electing')
         ON CONFLICT (owner_id, network_fingerprint) DO NOTHING`,
        [input.ownerId, input.networkFingerprint]
    );
    // Both networks, locked in id order: two moves in opposite directions
    // cannot wait on each other.
    const networksResult = await client.query<NetworkRow>(
        `SELECT id, owner_id, network_fingerprint, active_hub_device_id,
                topology_epoch, next_join_rank, topology_state
         FROM device_networks
         WHERE owner_id = $1 AND (network_fingerprint = $2 OR id = $3)
         ORDER BY id
         FOR UPDATE`,
        [input.ownerId, input.networkFingerprint, device.network_id]
    );
    const target = networksResult.rows.find(
        network => network.network_fingerprint === input.networkFingerprint
    );
    if (!target) throw new Error('Unable to lock the reported device network');
    if (device.network_id === target.id) return null;
    const source = networksResult.rows.find(network => network.id === device.network_id) ?? null;

    const joinRank = toSafeInteger(target.next_join_rank, 'next_join_rank');
    const targetMembers = await client.query<{ has_members: boolean }>(
        `SELECT EXISTS (
             SELECT 1 FROM device_metadata WHERE network_id = $1
         ) AS has_members`,
        [target.id]
    );
    const becomesHub = (
        target.active_hub_device_id === null
        && !targetMembers.rows[0].has_members
    );
    await client.query(
        `UPDATE device_metadata
         SET network_id = $2, join_rank = $3, updated_at = NOW()
         WHERE id = $1`,
        [device.id, target.id, joinRank]
    );

    let left: { topology: TopologySnapshot; hubChanged: boolean; topologyOutboxId: number } | null = null;
    if (source) {
        const successorResult = await client.query<{ id: string }>(
            `SELECT id
             FROM device_metadata
             WHERE network_id = $1
             ORDER BY join_rank ASC, id ASC
             LIMIT 1`,
            [source.id]
        );
        const successorId = successorResult.rows[0]?.id ?? null;
        const emptied = successorId === null;
        const movedActiveHub = source.active_hub_device_id === device.id;
        const hubChanged = movedActiveHub || source.active_hub_device_id === null;
        await client.query(
            `UPDATE device_networks
             SET active_hub_device_id = $2,
                 topology_epoch = topology_epoch + 1,
                 topology_state = CASE
                     WHEN $3::boolean THEN 'empty'
                     WHEN $4::boolean THEN 'electing'
                     ELSE topology_state
                 END,
                 updated_at = NOW()
             WHERE id = $1`,
            [
                source.id,
                hubChanged ? successorId : source.active_hub_device_id,
                emptied,
                hubChanged,
            ]
        );
        const topology = await loadTopologySnapshot(client, source.id);
        const topologyOutboxId = await recordTopologyEvent(
            client,
            topology,
            emptied ? 'network_empty' : 'membership_changed',
            emptied ? 'network_emptied' : movedActiveHub ? 'hub_moved_away' : 'device_moved_away',
            {
                type: 'move',
                device_id: device.id,
                mac: device.mac,
                hub_changed: hubChanged,
            }
        );
        left = { topology, hubChanged, topologyOutboxId };
    }

    await client.query(
        `UPDATE device_networks
         SET active_hub_device_id = CASE
                 WHEN $3::boolean THEN $2
                 ELSE active_hub_device_id
             END,
             topology_epoch = topology_epoch + 1,
             next_join_rank = next_join_rank + 1,
             topology_state = CASE
                 WHEN $3::boolean THEN 'stable'
                 ELSE topology_state
             END,
             updated_at = NOW()
         WHERE id = $1`,
        [target.id, device.id, becomesHub]
    );
    const topology = await loadTopologySnapshot(client, target.id);
    const topologyOutboxId = await recordTopologyEvent(
        client,
        topology,
        'membership_changed',
        'device_moved_in',
        {
            type: 'move',
            device_id: device.id,
            mac: device.mac,
            hub_changed: becomesHub,
        }
    );

    return {
        device: { ...device, network_id: target.id, join_rank: joinRank },
        left,
        joined: { topology, hubChanged: becomesHub, topologyOutboxId },
    };
}

/**
 * A claimed device reported [networkFingerprint] (MQTT Worker, presence):
 * moves it there when it is a Hub–Node device grouped elsewhere. A quick read
 * first, so the usual "already there" costs no lock.
 */
export async function reconcileReportedNetwork(
    pool: Pool,
    input: {
        mac: string;
        networkFingerprint: string;
        supportsHubNode: (productId: string) => boolean;
    }
) {
    const current = await pool.query<{
        owner_id: string;
        product_id: string;
        network_fingerprint: string | null;
    }>(
        `SELECT device.owner_id, device.product_id, network.network_fingerprint
         FROM device_metadata AS device
         LEFT JOIN device_networks AS network ON network.id = device.network_id
         WHERE device.mac = $1`,
        [input.mac]
    );
    const row = current.rows[0];
    if (
        !row
        || !input.supportsHubNode(row.product_id)
        || row.network_fingerprint === input.networkFingerprint
    ) {
        return null;
    }

    const client = await pool.connect();
    try {
        await client.query('BEGIN');
        const moved = await moveTopologyMembership(client, {
            ownerId: row.owner_id,
            mac: input.mac,
            networkFingerprint: input.networkFingerprint,
        });
        await client.query('COMMIT');
        return moved;
    } catch (error) {
        await client.query('ROLLBACK');
        throw error;
    } finally {
        client.release();
    }
}

export async function transitionTopologyForHubFailure(
    client: PoolClient,
    input: {
        networkId: string;
        expectedEpoch: number;
        candidateDeviceId: string | null;
    }
) {
    const networkResult = await client.query<NetworkRow>(
        `SELECT id, owner_id, network_fingerprint, active_hub_device_id,
                topology_epoch, next_join_rank, topology_state
         FROM device_networks
         WHERE id = $1
         FOR UPDATE`,
        [input.networkId]
    );
    if (networkResult.rows.length !== 1) return null;
    const network = networkResult.rows[0];
    if (
        toSafeInteger(network.topology_epoch, 'topology_epoch')
            !== input.expectedEpoch
        || network.topology_state === 'empty'
    ) {
        return null;
    }

    const previousHubResult = network.active_hub_device_id
        ? await client.query<{ id: string; mac: string }>(
            `SELECT id, mac
             FROM device_metadata
             WHERE id = $1 AND network_id = $2`,
            [network.active_hub_device_id, network.id]
        )
        : { rows: [] as { id: string; mac: string }[] };
    const previousHub = previousHubResult.rows[0] || null;

    let candidate: { id: string; mac: string } | null = null;
    if (input.candidateDeviceId) {
        const candidateResult = await client.query<{ id: string; mac: string }>(
            `SELECT id, mac
             FROM device_metadata
             WHERE id = $1
               AND network_id = $2
               AND is_active = true`,
            [input.candidateDeviceId, network.id]
        );
        candidate = candidateResult.rows[0] || null;
        if (!candidate || candidate.id === network.active_hub_device_id) {
            return null;
        }
    }

    if (
        !candidate
        && network.topology_state === 'degraded_direct'
        && network.active_hub_device_id === null
    ) {
        return null;
    }

    await client.query(
        `UPDATE device_networks
         SET active_hub_device_id = $2,
             topology_epoch = topology_epoch + 1,
             topology_state = $3,
             updated_at = NOW()
         WHERE id = $1`,
        [
            network.id,
            candidate?.id ?? null,
            candidate ? 'electing' : 'degraded_direct',
        ]
    );

    const topology = await loadTopologySnapshot(client, network.id);
    await recordTopologyEvent(
        client,
        topology,
        'hub_election_started',
        candidate ? 'hub_failover_started' : 'hub_degraded_no_candidate',
        {
            type: 'hub_failure',
            device_id: candidate?.id || previousHub?.id || '',
            mac: candidate?.mac || previousHub?.mac || '',
            hub_changed: true,
        }
    );
    return topology;
}

export async function acknowledgeHubAssignment(
    client: PoolClient,
    input: {
        networkId: string;
        expectedEpoch: number;
        hubDeviceId: string;
        status: 'ready' | 'error';
    }
) {
    const networkResult = await client.query<NetworkRow>(
        `SELECT id, owner_id, network_fingerprint, active_hub_device_id,
                topology_epoch, next_join_rank, topology_state
         FROM device_networks
         WHERE id = $1
         FOR UPDATE`,
        [input.networkId]
    );
    if (networkResult.rows.length !== 1) return null;
    const network = networkResult.rows[0];
    if (
        toSafeInteger(network.topology_epoch, 'topology_epoch')
            !== input.expectedEpoch
        || network.active_hub_device_id !== input.hubDeviceId
    ) {
        return null;
    }
    if (network.topology_state === 'stable' && input.status === 'ready') {
        return loadTopologySnapshot(client, network.id);
    }
    if (network.topology_state !== 'electing') return null;

    const hubResult = await client.query<{ id: string; mac: string }>(
        `SELECT id, mac
         FROM device_metadata
         WHERE id = $1 AND network_id = $2`,
        [input.hubDeviceId, network.id]
    );
    if (hubResult.rows.length !== 1) return null;
    const hub = hubResult.rows[0];

    await client.query(
        `UPDATE device_networks
         SET active_hub_device_id = $2,
             topology_epoch = topology_epoch + 1,
             topology_state = $3,
             updated_at = NOW()
         WHERE id = $1`,
        [
            network.id,
            input.status === 'ready' ? hub.id : null,
            input.status === 'ready' ? 'stable' : 'degraded_direct',
        ]
    );
    const topology = await loadTopologySnapshot(client, network.id);
    await recordTopologyEvent(
        client,
        topology,
        input.status === 'ready' ? 'network_stable' : 'hub_changed',
        input.status === 'ready'
            ? 'hub_assignment_ready'
            : 'hub_assignment_failed',
        {
            type: 'hub_ack',
            device_id: hub.id,
            mac: hub.mac,
            hub_changed: input.status === 'error',
        }
    );
    return topology;
}
