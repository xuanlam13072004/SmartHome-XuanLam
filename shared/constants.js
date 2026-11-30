'use strict';

const REDIS_CHANNELS = {
    DEVICE_TELEMETRY: 'device.telemetry',
    DEVICE_EVENT: 'device.event',
    DEVICE_STATUS: 'device.status',
    DEVICE_OPERATION: 'device.operation',
    DEVICE_CREDENTIAL: 'device.credential',
    DEVICE_CONTEXT_INVALIDATED: 'device.context.invalidated',
    TOPOLOGY_UPDATED: 'topology.updated',
    TOPOLOGY_REMOVED: 'topology.removed',
    TOPOLOGY_HUB_ACK: 'topology.hub.ack',
    // Media relay drops viewers/ingest of these sessions immediately (camera-contract 7.5).
    MEDIA_SESSION_REVOKED: 'media.session.revoked',
    // { account_id, session_ids?: string[], all?: true }: realtime closes those sockets.
    ACCOUNT_SESSIONS_REVOKED: 'account.sessions.revoked',
    // { mac, access_account_ids: string[], removed_account_ids: string[] }: who may see a device changed.
    DEVICE_ACCESS_CHANGED: 'device.access.changed',
    // { account_id, event, data }: a personal event (invitation received, member joined…) for one account.
    ACCOUNT_EVENT: 'account.event',
    // { id }: an automation was created, changed or deleted; Gateways reload it.
    AUTOMATION_CHANGED: 'automation.changed',
    // { mac, network_fingerprint }: a claimed device reports a local network
    // other than the one it is grouped in; the Gateway moves it (Hub–Node).
    DEVICE_NETWORK_REPORTED: 'device.network.reported',
};

const OPERATION_STATUS = {
    ACCEPTED: 'accepted',
    QUEUED: 'queued',
    DISPATCHED: 'dispatched',
    EXECUTING: 'executing',
    SUCCEEDED: 'succeeded',
    REJECTED: 'rejected',
    FAILED: 'failed',
    TIMED_OUT: 'timed_out',
    CANCELLED: 'cancelled',
};

const TERMINAL_OPERATION_STATUSES = new Set([
    OPERATION_STATUS.SUCCEEDED,
    OPERATION_STATUS.REJECTED,
    OPERATION_STATUS.FAILED,
    OPERATION_STATUS.TIMED_OUT,
    OPERATION_STATUS.CANCELLED,
]);

const CACHE_PREFIXES = {
    OWNER_OF: 'owner_of:',
    PRODUCT_OF: 'product_of:',
    CATALOG_REVISION_OF: 'catalog_revision_of:',
    ONLINE_LEASE: 'device:online:',
    TOPOLOGY_NETWORK: 'topology:network:',
    TOPOLOGY_DEVICE: 'topology:device:',
    TOPOLOGY_ROUTE: 'topology:route:',
    TOPOLOGY_REMOVED: 'topology:removed:',
    HUB_LEASE: 'topology:hub:lease:',
    OPERATION_ROUTE: 'operation:route:',
    ELECTION_LOCK: 'topology:election:lock:',
    ELECTION_FAILED: 'topology:election:failed:',
    // Projection of an authorized media session for the media relay (camera-contract 6.3).
    MEDIA_SESSION: 'media:session:',
    // Local network a device not claimed yet reported (presence); read at claim (Hub–Node).
    REPORTED_NETWORK: 'device:reported_network:',
    // One move request per device at a time while the Gateway applies it.
    NETWORK_RECONCILE_THROTTLE: 'topology:reconcile:',
};

module.exports = {
    CACHE_PREFIXES,
    OPERATION_STATUS,
    REDIS_CHANNELS,
    TERMINAL_OPERATION_STATUSES,
};
