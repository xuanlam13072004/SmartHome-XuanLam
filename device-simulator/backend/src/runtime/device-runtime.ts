import crypto from 'node:crypto';
import type { FastifyBaseLogger } from 'fastify';
import type { MqttClient } from 'mqtt';
import type { ProductCatalog } from '../catalog/loader';
import { env } from '../config/env';
import type {
    SimulatedDeviceRecord,
    TransportMode,
} from '../domain/registry';
import { recordSimulatorEvent } from '../events/service';
import {
    type DeviceOperation,
    parseDeviceOperation,
} from '../generation/operation-validation';
import {
    applyOperationToState,
    type DeviceState,
    type DeviceStatePatch,
    evolveState,
    generateInitialState,
    patchDeviceState,
    removeCatalogConstants,
} from '../generation/telemetry-generator';
import { getMongoDb } from '../infrastructure/mongodb/client';
import { apiGateway } from '../infrastructure/api-gateway/client';
import { accessTokenFor } from '../security/user-session';
import { DeviceEnvironment, findModelOwnedPatch, homeRegion, type Interventions } from '../environment/home-model';
import { MQ2, SENSOR_SAMPLE_MS } from '../environment/parameters';
import { getWeatherFeed } from '../environment/weather-feed';
import { findScenario, scenarioProductMatches, type ScenarioAction } from '../scenarios/catalog';
import { ScenarioRun, type SystemVerification } from '../scenarios/runner';
import {
    type BrokerCredentials,
    createDeviceMqttClient,
    resolveMqttTopic,
} from '../infrastructure/mqtt/client';
import { getRunMetricsService } from '../metrics/service';
import { decrypt, encrypt } from '../security/crypto';
import { startupDelayMs } from './scheduling';
import { cameraOperationOutcome, DeviceOperationRejection } from './camera-controller';
import { openSealedEnvelope, pinFromAccessProof } from './sealed-envelope';
import { productHasSecurityCamera, VirtualSecurityCamera } from './security-camera';
import { getMediaStore } from '../media';
import { getTelemetryScheduler } from './telemetry-scheduler';
import { isLoginRefused } from './connect-scheduler';
import { getRegistryWriter } from './registry-writer';
import {
    registerPresenceHeartbeat,
    unregisterPresenceHeartbeat,
} from './presence-heartbeat-scheduler';
import {
    assertSirenOperationAllowed,
    beginSirenTimer,
    completeSirenTimer,
    hazardIncidentOperation,
    hazardTransitionEvents,
    normalizeSirenState,
    pendingSirenTimerFromState,
    reconcileHazardSafetyState,
    resumeSiren,
    sirenResumeInstanceForOperation,
    sirenTimerPlanForPhysicalAction,
    sirenTimerPlanForOperation,
    type PhysicalSirenAction,
    type SirenTimerPlan,
} from './hazard-siren';
import {
    automaticRainClosePlan,
    beginRoofMotion,
    completeRoofMotion,
    normalizeRoofMotionState,
    pendingRoofMotionFromState,
    roofMotionPlanForOperation,
    SIMULATED_ROOF_MOTION_DURATION_MS,
    type RoofMotionPlan,
} from './roof-motion';
import {
    operationRouteMatchesAssignment,
    shouldApplyAssignment,
    type OperationRoute,
    type TopologyAssignment,
} from './topology';
import {
    assertVirtualDoorPositionAllowed,
    beginRemoteLockOperation,
    checkRemotePin,
    ENTRANCE_UNLOCK_WAIT_MS,
    type DeviceEventDraft,
    type EntranceSession,
    type EntranceTimerKind,
    type EntranceTransition,
    handleEntranceKey,
    handleEntranceTimer,
    initializeEntranceController,
    setEntranceDoorPosition,
} from './entrance-controller';
import {
    advanceIrrigation, initializeIrrigation, irrigationOperation, physicalIrrigation,
    stopIrrigation, type IrrigationSession, type IrrigationTransition,
} from './irrigation-controller';

export type BrokerMessageKind = 'telemetry' | 'device_event' | 'operation_ack' | 'presence';

export interface RuntimeTransportCoordinator {
    isRelayAvailable(device: DeviceRuntime): boolean;
    publishDeviceMessage(
        device: DeviceRuntime,
        kind: BrokerMessageKind,
        payload: Record<string, unknown>,
        operationRoute?: OperationRoute,
    ): Promise<void>;
    deliverRelayedOperation(hubMac: string, rawPayload: Buffer): Promise<void>;
    onBrokerAvailable(device: DeviceRuntime): void;
    onBrokerUnavailable(device: DeviceRuntime): void;
    /** The device's own broker login (username = MAC), from its registry record. */
    brokerCredentials(mac: string): Promise<BrokerCredentials>;
    /** The broker refused the device's login (retired, password changed, or its login table unreadable for a while). */
    onBrokerLoginRefused(mac: string, error: unknown): void;
    /** Connects the device again later, paced and slowly like any refusal (the connect scheduler). */
    reconnectAfterRefusal(device: DeviceRuntime): void;
    /** Retained assignment received on this device's own topology topic. */
    onTopologyMessage(mac: string, payload: Buffer): Promise<void>;
}


export interface DeviceRuntimeOptions {
    /** Factory device without an owner: stay in pairing mode until claimed. */
    awaitClaim?: boolean;
    /** The virtual user who owns it: their home's climate region and weather. */
    ownerAccountId?: string;
    /**
     * The local network the device is on (`deviceNetworkFingerprint`). A
     * Hub–Node device reports it in presence, before its claim too, so the
     * backend groups it with the owner's devices on the same network.
     */
    networkFingerprint?: string;
}

/** Reported values whose change makes the firmware publish at once (like its telemetryRequested). */
const SIGNATURE_PROPERTIES = [
    'risk_level', 'incident_state', 'audible_state', 'flame_detected', 'calibration_state',
    'sensor_state', 'water_availability', 'rain_detected', 'movement', 'pump_output_state',
];

interface OperationResult {
    status: 'succeeded' | 'rejected';
    reasonCode?: string;
    details?: Record<string, unknown>;
    expiresAt: number;
}

export class DeviceRuntime {
    private mqttClient: MqttClient | null = null;
    private state: DeviceState;
    private seq: number;
    private isPaused = false;
    private desiredOnline = false;
    private isPublishing = false;
    private pendingImmediateTelemetry = false;
    private connectPromise: Promise<void> | null = null;
    private seqLeaseEnd = 0;
    private seqLease: Promise<void> | null = null;
    private lastTelemetryAt: Date | null = null;
    private assignment?: TopologyAssignment;
    private directFallbackOverride = false;
    private lastTopologyAckKey: string | null = null;
    private roofMotionTimer: NodeJS.Timeout | null = null;
    private sirenTimer: NodeJS.Timeout | null = null;
    private entranceTimer: NodeJS.Timeout | null = null;
    private entranceSession: EntranceSession | null = null;
    private irrigationSession: IrrigationSession | null = null;
    private irrigationTimer: NodeJS.Timeout | null = null;
    private pendingIrrigationEvents: DeviceEventDraft[] = [];
    private readonly bootedAt = Date.now();
    private readonly environment: DeviceEnvironment;
    private readonly ownerAccountId?: string;
    private sensorTimer: NodeJS.Timeout | null = null;
    private scenario: ScenarioRun | null = null;
    private lastScenario: ScenarioRun | null = null;
    private disposed = false;
    private lastPacket: Record<string, unknown> | null = null;
    private loginRefused = false;
    private stateMutationQueue: Promise<void> = Promise.resolve();
    private readonly operationResults = new Map<string, OperationResult>();
    private readonly logger: FastifyBaseLogger;
    private readonly camera: VirtualSecurityCamera | null = null;
    private readonly awaitClaim: boolean;
    /** Reported only by a Product with Hub–Node (it has the radio to relay). */
    private readonly networkFingerprint?: string;

    constructor(
        private readonly simulationRunId: string,
        private readonly mac: string,
        private readonly product: ProductCatalog,
        private readonly intervalMs: number,
        private readonly telemetryJitterPercent: number,
        private readonly startupRampMs: number,
        initialSeq: number,
        logger: FastifyBaseLogger,
        private readonly transportCoordinator: RuntimeTransportCoordinator,
        initialState?: DeviceState,
        initialAssignment?: TopologyAssignment,
        private accessPin?: string,
        storedIrrigationSession?: IrrigationSession,
        options: DeviceRuntimeOptions = {},
    ) {
        this.awaitClaim = Boolean(options.awaitClaim);
        this.networkFingerprint = product.connectivity_profiles?.includes('hub_node')
            ? options.networkFingerprint
            : undefined;
        this.seq = initialSeq;
        this.logger = logger.child({
            mac,
            productId: product.product_id,
            catalogRevision: product.catalog_revision,
        });
        this.state = reconcileHazardSafetyState(normalizeSirenState(
            normalizeRoofMotionState(initialState
                ? removeCatalogConstants(initialState, product)
                : generateInitialState(product), product),
            product,
        ), product);
        this.ownerAccountId = options.ownerAccountId;
        this.environment = new DeviceEnvironment({
            mac,
            region: homeRegion(options.ownerAccountId, mac),
            product,
            state: this.state,
            bootedAtMs: this.bootedAt,
        });
        // The first sample at power-on: readings replace whatever the snapshot held.
        this.state = this.computeEnvironment(Date.now()).state;
        const entrance = initializeEntranceController(
            this.state,
            product,
            Boolean(accessPin),
        );
        if (entrance) {
            this.state = entrance.state;
            this.entranceSession = entrance.session;
            if (entrance.timer) {
                this.scheduleEntranceTimer(entrance.timer.kind, entrance.timer.delay_ms);
            }
        }
        this.assignment = initialAssignment;
        const irrigation = initializeIrrigation(this.state, product, storedIrrigationSession);
        if (irrigation) {
            this.state = irrigation.state;
            this.irrigationSession = irrigation.session;
            this.pendingIrrigationEvents = irrigation.events;
            this.scheduleIrrigationTick();
        }
        this.resumeRoofMotionFromState();
        this.resumeSirenTimerFromState();
        this.ensureSensorSampling();
        if (productHasSecurityCamera(product)) {
            this.camera = new VirtualSecurityCamera({
                mac: this.mac,
                runId: this.simulationRunId,
                product,
                assignment: () => this.assignment,
                claimedDeviceId: async () => (await getMongoDb()
                    .collection<SimulatedDeviceRecord>('simulated_devices')
                    .findOne({ mac: this.mac }, { projection: { device_id: 1 } }))?.device_id ?? null,
                requestReportedSync: () => this.syncCameraReported(),
                emitEvent: (draft) => this.emitDeviceEvent(draft),
                log: (level, message, data) => this.logger[level](data || {}, message),
            }, getMediaStore());
            // Firmware-owned camera state never survives a restart: the image
            // source is gone until the dashboard reconnects the webcam.
            mergeReportedState(this.state, this.camera.reported());
        }
    }

    get id(): string {
        return this.mac;
    }

    /** Virtual camera firmware, for Products with camera_stream + video_recording. */
    get securityCamera(): VirtualSecurityCamera | null {
        return this.camera;
    }

    /**
     * Pairing mode of a factory device: it holds a broker session and listens
     * on its own topology topic, but has no owner yet, so it publishes nothing
     * until the backend's claim assignment arrives.
     */
    get awaitingClaim(): boolean {
        return this.awaitClaim && !this.assignment;
    }

    get connected(): boolean {
        if (!this.desiredOnline || this.awaitingClaim) return false;
        return this.effectiveTransportMode === 'relay'
            ? this.transportCoordinator.isRelayAvailable(this)
            : Boolean(this.mqttClient?.connected);
    }

    get brokerConnected(): boolean {
        return Boolean(this.mqttClient?.connected);
    }

    /** False once disposed or refused by the broker: queued connection attempts are dropped (connect scheduler). */
    get canConnect(): boolean {
        return !this.disposed;
    }

    /**
     * The broker refused this device's login: no telemetry until a login works
     * again (the connect scheduler keeps trying, a minute and more apart).
     * Returns true for the first refusal of a series, the one worth reporting.
     */
    markLoginRefused(): boolean {
        const first = !this.loginRefused;
        this.loginRefused = true;
        this.stopTelemetry();
        this.stopPresenceHeartbeat();
        void this.updateRuntimeState('auth_rejected');
        return first;
    }

    /** The last telemetry packet this device published (what "MQTT gần nhất" shows). */
    get lastTelemetryPacket(): Record<string, unknown> | null {
        return this.lastPacket;
    }

    /** Live state; the registry copy is written in batches and may lag. */
    get stateSnapshot(): DeviceState {
        return this.state;
    }

    get lastTelemetry(): Date | null {
        return this.lastTelemetryAt;
    }

    /** Runtime state as the registry would record it now. */
    get liveRuntimeState(): SimulatedDeviceRecord['runtime_state'] {
        if (this.loginRefused) return 'auth_rejected';
        if (this.isPaused) return 'paused';
        if (this.awaitingClaim) return this.brokerConnected ? 'awaiting_claim' : 'offline';
        return this.connected ? 'online' : 'offline';
    }

    get runId(): string {
        return this.simulationRunId;
    }

    get paused(): boolean {
        return this.isPaused;
    }

    get topology(): TopologyAssignment | undefined {
        return this.assignment;
    }

    get effectiveTransportMode(): TransportMode | 'direct' {
        if (!this.assignment) return 'direct';
        if (
            this.assignment.role === 'node'
            && (
                this.directFallbackOverride
                || this.assignment.transport_mode === 'direct_fallback'
            )
        ) {
            return 'direct_fallback';
        }
        return this.assignment.transport_mode;
    }

    async connect(): Promise<void> {
        if (this.disposed) throw new Error('Virtual device runtime has been disposed');
        this.desiredOnline = true;
        // A refused login stays marked until a login works ('connect' clears it),
        // so a series of refusals is reported once.
        this.resumeRoofMotionFromState();
        await this.reconcileTransport();
    }

    async dispose(): Promise<void> {
        if (this.disposed) return;
        this.disposed = true;
        await this.camera?.dispose().catch((error) => this.logger.warn(
            { err: error },
            'Virtual camera did not close its recording cleanly',
        ));
        this.cancelRoofMotion();
        this.cancelSirenTimer();
        this.cancelEntranceTimer();
        if (this.irrigationTimer) clearTimeout(this.irrigationTimer);
        this.irrigationTimer = null;
        if (this.sensorTimer) clearTimeout(this.sensorTimer);
        this.sensorTimer = null;
        this.scenario?.finish(Date.now(), true);
        await this.stateMutationQueue.catch(() => undefined);
        if (this.irrigationSession) {
            await this.applyIrrigationTransition(stopIrrigation(this.state, this.irrigationSession, this.product, 'controller_restart'), false);
        }
        await this.disconnect();
        // Nothing of this runtime may land after the caller's own registry writes.
        await getRegistryWriter().writeNow(this.mac).catch((error) => this.logger.warn(
            { err: error },
            'Could not write the final registry state of a stopped device',
        ));
        await this.releaseSequenceLease().catch(() => undefined);
    }

    async disconnect(): Promise<void> {
        const wasOperational = this.connected;
        this.desiredOnline = false;
        this.stopTelemetry();
        this.stopPresenceHeartbeat();
        if (wasOperational) {
            await this.publishPresence('offline').catch((error) => {
                this.logger.warn({ err: error }, 'Could not publish virtual device offline status');
            });
        }
        this.setOnlineDiagnostic(false);
        await this.persistRegistryState(this.lastTelemetryAt || new Date(), true);
        await this.releaseBrokerConnection();
        this.transportCoordinator.onBrokerUnavailable(this);
        await this.updateRuntimeState('offline');
    }

    async pause(): Promise<void> {
        this.isPaused = true;
        this.stopTelemetry();
        await this.persistRegistryState(this.lastTelemetryAt || new Date(), true);
        await this.updateRuntimeState('paused');
    }

    async resume(): Promise<void> {
        if (this.disposed) throw new Error('Virtual device runtime has been disposed');
        this.isPaused = false;
        if (!this.desiredOnline) this.desiredOnline = true;
        this.resumeRoofMotionFromState();
        await this.reconcileTransport();
    }

    async publishNow(): Promise<void> {
        if (!this.connected) throw new Error('Virtual device transport is unavailable');
        await this.serializeStateMutation(() => this.publishTelemetry(false));
    }

    async resetState(): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            this.cancelRoofMotion();
            this.cancelSirenTimer();
            this.cancelEntranceTimer();
            const irrigation = initializeIrrigation(generateInitialState(this.product), this.product);
            this.irrigationSession = irrigation?.session || null;
            this.scenario?.finish(Date.now(), true);
            this.environment.resetPhysical();
            this.environment.reboot();
            const previousStateVersion = this.state.state_version;
            const next = reconcileHazardSafetyState(
                generateInitialState(this.product),
                this.product,
            );
            const entrance = initializeEntranceController(
                next,
                this.product,
                Boolean(this.accessPin),
            );
            this.state = entrance?.state || next;
            this.entranceSession = entrance?.session || null;
            this.state = this.computeEnvironment(Date.now()).state;
            this.state.state_version = previousStateVersion + 1;
            this.ensureSensorSampling();
            await this.persistRegistryState(new Date(), true);
            if (this.connected) await this.publishTelemetry(false);
            return this.state;
        });
    }

    async patchState(patch: DeviceStatePatch): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            const product = this.product;
            const pump = product.capability_instances.find(i => i.capability_id === 'irrigation_pump');
            if (pump && patch.instances?.[pump.instance_id]) {
                throw new Error('Pump state is controlled by virtual firmware; use the physical pump action or a backend operation');
            }
            if (this.camera && (
                patch.instances?.[this.camera.cameraInstanceId]
                || patch.instances?.[this.camera.recordingInstanceId]
            )) {
                throw new Error('Camera and recording state are reported by the virtual camera firmware; use the webcam controls');
            }
            const owned = findModelOwnedPatch(product, patch);
            if (owned) {
                throw new Error(`${owned} is measured by a virtual sensor; change the environment instead (POST /api/devices/:mac/environment)`);
            }
            this.state = reconcileHazardSafetyState(
                patchDeviceState(this.state, product, patch),
                product,
            );
            if (this.entranceSession) {
                const lcd = product.capability_instances.find(
                    (instance) => instance.capability_id === 'character_display_4x20',
                );
                const reportedPatch = lcd
                    ? patch.instances?.[lcd.instance_id]?.reported
                    : undefined;
                if (lcd && reportedPatch?.display_source === 'custom') {
                    const lines = this.state.instances[lcd.instance_id]?.reported.displayed_lines;
                    this.entranceSession.custom_lcd_lines = Array.isArray(lines)
                        ? Array.from({ length: 4 }, (_, index) => String(lines[index] || '').slice(0, 20))
                        : undefined;
                } else if (reportedPatch?.display_source === 'firmware') {
                    this.entranceSession.custom_lcd_lines = undefined;
                }
            }
            const movementWasPatched = product.capability_instances.some(instance => (
                instance.capability_id === 'cover_controller'
                && Object.prototype.hasOwnProperty.call(
                    patch.instances?.[instance.instance_id]?.reported || {},
                    'movement',
                )
            ));
            if (movementWasPatched) {
                this.cancelRoofMotion();
                this.resumeRoofMotionFromState();
            }
            const sirenWasPatched = product.capability_instances.some(instance => (
                instance.capability_id === 'alarm_siren'
                && ['audible_state', 'mute_until'].some(property => (
                    Object.prototype.hasOwnProperty.call(
                        patch.instances?.[instance.instance_id]?.reported || {},
                        property,
                    )
                ))
            ));
            if (sirenWasPatched) {
                this.cancelSirenTimer();
                this.resumeSirenTimerFromState();
            }
            const automaticClose = automaticRainClosePlan(product, this.state);
            if (!movementWasPatched && automaticClose?.shouldMove) {
                this.state = beginRoofMotion(this.state, automaticClose);
                this.scheduleRoofMotion(automaticClose);
            }
            await this.persistRegistryState(new Date(), true);
            if (this.irrigationSession) {
                await this.applyIrrigationTransition(advanceIrrigation(this.state, this.irrigationSession, product), false);
            }
            if (this.connected) await this.publishTelemetry(false);
            return this.state;
        });
    }

    async performPhysicalIrrigationAction(action: 'start' | 'stop'): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            if (!this.irrigationSession) throw new Error('This virtual device has no irrigation controller');
            await this.applyIrrigationTransition(physicalIrrigation(this.state, this.irrigationSession, this.product, action));
            return this.state;
        });
    }

    async performPhysicalSirenAction(
        action: PhysicalSirenAction,
        durationSeconds = 0,
    ): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            if (action === 'resume_siren') {
                const instance = this.product.capability_instances.find(item => (
                    item.capability_id === 'alarm_siren'
                    && this.product.operations[`${item.instance_id}.resume_siren`]
                ));
                if (!instance) throw new Error('This Product cannot re-arm the siren');
                this.cancelSirenTimer();
                this.state = resumeSiren(this.state, instance.instance_id);
                await this.persistRegistryState(new Date(), true);
                if (!this.isPaused && this.connected) await this.publishTelemetry(false);
                await recordSimulatorEvent({
                    type: 'device.local_siren_resumed',
                    severity: 'info',
                    run_id: this.simulationRunId,
                    mac: this.mac,
                    message: 'Physical button re-armed the virtual siren before its mute deadline',
                    data: { source: 'simulator_physical_panel' },
                });
                return this.state;
            }
            const plan = sirenTimerPlanForPhysicalAction(
                this.product,
                action,
                durationSeconds,
            );
            assertSirenOperationAllowed(this.state, plan);
            this.state = beginSirenTimer(this.state, plan);
            await this.persistRegistryState(new Date(), true);
            this.scheduleSirenTimer(plan);
            if (!this.isPaused && this.connected) await this.publishTelemetry(false);
            await recordSimulatorEvent({
                type: action === 'mute_siren'
                    ? 'device.local_siren_muted'
                    : 'device.local_siren_tested',
                severity: action === 'mute_siren' ? 'warning' : 'info',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: action === 'mute_siren'
                    ? `Physical mute button silenced the virtual siren for ${durationSeconds} seconds`
                    : `Physical siren test started for ${durationSeconds} seconds`,
                data: {
                    source: 'simulator_physical_panel',
                    duration_seconds: durationSeconds,
                },
            });
            return this.state;
        });
    }

    get entranceStatus(): EntranceSession | null {
        return this.entranceSession ? { ...this.entranceSession, pin_buffer: '' } : null;
    }

    async pressEntranceKey(key: string): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            if (!this.entranceSession || !this.accessPin) {
                throw new Error('This virtual device has no configured entrance keypad');
            }
            const next = handleEntranceKey(
                this.state,
                this.entranceSession,
                this.product,
                this.accessPin,
                key,
            );
            await this.applyEntranceTransition(next);
            return this.state;
        });
    }

    async setEntranceDoorPosition(
        angleDegrees: number,
        sensorState: 'calibrating' | 'ready' | 'fault' = 'ready',
    ): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            if (!this.entranceSession) {
                throw new Error('This virtual device has no MPU6050 door-position runtime');
            }
            assertVirtualDoorPositionAllowed(
                this.state,
                this.product,
                angleDegrees,
                sensorState,
            );
            const next = setEntranceDoorPosition(
                this.state,
                this.entranceSession,
                this.product,
                angleDegrees,
                sensorState,
            );
            await this.applyEntranceTransition(next);
            return this.state;
        });
    }

    async applyTopologyAssignment(incoming: TopologyAssignment): Promise<boolean> {
        if (!shouldApplyAssignment(this.assignment, incoming)) return false;
        this.assignment = incoming;
        this.directFallbackOverride = false;
        this.lastTopologyAckKey = null;
        await this.camera?.onAssignment(incoming);

        await getMongoDb().collection<SimulatedDeviceRecord>('simulated_devices').updateOne(
            { mac: this.mac },
            {
                $set: {
                    network_id: incoming.network_id,
                    join_rank: incoming.join_rank,
                    topology_role: incoming.role,
                    topology_epoch: incoming.topology_epoch,
                    topology_state: incoming.topology_state,
                    active_hub_mac: incoming.active_hub_mac,
                    transport_mode: incoming.transport_mode,
                    updated_at: new Date(),
                },
            },
        );

        if (this.desiredOnline) await this.reconcileTransport();
        await recordSimulatorEvent({
            type: 'device.topology_assigned',
            severity: 'info',
            run_id: this.simulationRunId,
            mac: this.mac,
            message: `Applied ${incoming.role} assignment for topology epoch ${incoming.topology_epoch}`,
            data: {
                network_id: incoming.network_id,
                topology_epoch: incoming.topology_epoch,
                topology_state: incoming.topology_state,
                role: incoming.role,
                transport_mode: incoming.transport_mode,
                active_hub_mac: incoming.active_hub_mac,
            },
        }).catch(() => undefined);
        return true;
    }

    async activateDirectFallback(): Promise<void> {
        if (!this.assignment || this.assignment.role !== 'node') return;
        if (this.directFallbackOverride) return;
        this.directFallbackOverride = true;
        await getMongoDb().collection<SimulatedDeviceRecord>('simulated_devices').updateOne(
            { mac: this.mac },
            {
                $set: {
                    transport_mode: 'direct_fallback',
                    updated_at: new Date(),
                },
            },
        );
        if (this.desiredOnline) await this.reconcileTransport();
        await recordSimulatorEvent({
            type: 'device.direct_fallback',
            severity: 'warning',
            run_id: this.simulationRunId,
            mac: this.mac,
            message: 'Node switched to direct MQTT fallback because its Hub is unavailable',
            data: {
                network_id: this.assignment.network_id,
                topology_epoch: this.assignment.topology_epoch,
                active_hub_mac: this.assignment.active_hub_mac,
            },
        }).catch(() => undefined);
    }

    async receiveOperation(rawPayload: Buffer, originMac: string): Promise<void> {
        if (this.disposed) throw new Error('Virtual device runtime has been disposed');
        await this.serializeStateMutation(() => this.handleControlMessage(
            rawPayload,
            originMac.trim().toUpperCase(),
        ));
    }

    async publishBrokerMessage(
        kind: BrokerMessageKind | 'topology_ack',
        payload: Record<string, unknown>,
    ): Promise<void> {
        if (!this.mqttClient?.connected) {
            throw new Error(`MQTT transport for ${this.mac} is unavailable`);
        }
        const topicTemplate = kind === 'telemetry'
            ? env.MQTT_TELEMETRY_TOPIC
            : kind === 'device_event'
                ? env.MQTT_EVENT_TOPIC
            : kind === 'operation_ack'
                ? env.MQTT_ACK_TOPIC
                : kind === 'presence'
                    ? env.MQTT_STATUS_TOPIC
                    : env.MQTT_TOPOLOGY_ACK_TOPIC;
        const topic = resolveMqttTopic(topicTemplate, this.mac);
        await new Promise<void>((resolve, reject) => {
            this.mqttClient?.publish(
                topic,
                JSON.stringify(payload),
                { qos: 1 },
                (error) => error ? reject(error) : resolve(),
            );
        });
    }

    private requiresBrokerConnection(): boolean {
        return this.effectiveTransportMode !== 'relay';
    }

    private async reconcileTransport(): Promise<void> {
        if (!this.desiredOnline) return;
        if (
            this.assignment?.transport_mode === 'relay'
            && !this.directFallbackOverride
            && !this.transportCoordinator.isRelayAvailable(this)
        ) {
            await this.activateDirectFallback();
            return;
        }
        if (this.requiresBrokerConnection()) {
            await this.ensureBrokerConnection();
            await this.refreshSubscriptions();
        } else {
            await this.releaseBrokerConnection();
        }

        if (this.awaitingClaim) {
            this.stopTelemetry();
            await this.updateRuntimeState(this.brokerConnected ? 'awaiting_claim' : 'offline');
            // No owner yet: the only presence is which local network it is on
            // (no assignment, so no transport), for the claim to group it.
            if (this.brokerConnected && this.networkFingerprint) {
                this.startPresenceHeartbeat();
                await this.publishPresence('online').catch((error) => {
                    this.logger.warn({ err: error }, 'Could not report the local network before the claim');
                });
            } else {
                this.stopPresenceHeartbeat();
            }
            return;
        }

        if (this.connected) {
            await this.updateRuntimeState(this.isPaused ? 'paused' : 'online');
            this.startPresenceHeartbeat();
            if (!this.isPaused) this.startTelemetry();
            await this.publishPresence('online').catch((error) => {
                this.logger.warn({ err: error }, 'Could not publish virtual device online status');
            });
            await this.flushPendingDeviceEvents();
            await this.publishTopologyReadyAck();
        } else {
            this.stopTelemetry();
            this.stopPresenceHeartbeat();
            await this.updateRuntimeState('offline');
        }
    }

    private async ensureBrokerConnection(): Promise<void> {
        if (this.mqttClient?.connected) return;
        if (this.connectPromise) return this.connectPromise;

        // A refused login is not retried here: the connect scheduler reports it
        // and tries again later, paced with every other device.
        const connecting = this.transportCoordinator.brokerCredentials(this.mac)
            .then(credentials => this.openBrokerConnection(credentials));
        this.connectPromise = connecting;
        connecting.catch(() => {
            if (this.connectPromise === connecting) this.connectPromise = null;
        });
        return connecting;
    }

    private openBrokerConnection(credentials: BrokerCredentials): Promise<void> {
        return new Promise<void>((resolve, reject) => {
            const client = createDeviceMqttClient(this.mac, credentials);
            this.mqttClient = client;
            let established = false;
            void this.updateRuntimeState('connecting');

            const onInitialError = (error: Error) => {
                client.off('connect', onInitialConnect);
                client.end(true);
                if (this.mqttClient === client) this.mqttClient = null;
                this.connectPromise = null;
                reject(error);
            };
            const onInitialConnect = () => {
                client.off('error', onInitialError);
                established = true;
                this.connectPromise = null;
                resolve();
            };
            client.once('error', onInitialError);
            client.once('connect', onInitialConnect);

            client.on('connect', () => {
                this.loginRefused = false;
                this.logger.info(
                    { transportMode: this.effectiveTransportMode },
                    'Virtual device broker transport connected',
                );
                getRunMetricsService(this.logger).record(this.simulationRunId, {
                    mqtt_connects: 1,
                });
                this.transportCoordinator.onBrokerAvailable(this);
                void this.refreshSubscriptions()
                    .then(() => this.reconcileTransport())
                    .catch((error) => this.logger.error(
                        { err: error },
                        'Failed to reconcile virtual device after MQTT connect',
                    ));
            });

            client.on('message', (topic, payload) => {
                if (this.disposed) return;
                if (topic === this.topologyTopic()) {
                    void this.transportCoordinator.onTopologyMessage(this.mac, payload)
                        .catch((error) => this.logger.warn(
                            { err: error },
                            'Failed to apply topology assignment',
                        ));
                } else if (topic === this.controlTopic()) {
                    void this.serializeStateMutation(
                        () => this.handleControlMessage(payload, this.mac),
                    );
                } else if (topic === this.hubControlTopic()) {
                    void this.transportCoordinator
                        .deliverRelayedOperation(this.mac, payload)
                        .catch((error) => this.logger.warn(
                            { err: error },
                            'Hub rejected a relayed operation',
                        ));
                }
            });

            client.on('error', (error) => {
                if (established && isLoginRefused(error)) {
                    // The login worked before and is refused now: the device was
                    // retired, its password changed, or the broker cannot read its
                    // login table for a while. MQTT.js would knock every few
                    // seconds; the connect scheduler tries again minutes apart.
                    client.end(true);
                    if (this.mqttClient === client) this.mqttClient = null;
                    this.transportCoordinator.onBrokerLoginRefused(this.mac, error);
                    this.transportCoordinator.reconnectAfterRefusal(this);
                    return;
                }
                this.logger.error({ err: error }, 'Virtual device MQTT error');
                getRunMetricsService(this.logger).record(this.simulationRunId, {
                    mqtt_errors: 1,
                });
                void this.updateRuntimeState('mqtt_error');
            });

            client.on('offline', () => {
                this.logger.warn('Virtual device broker transport is offline');
                getRunMetricsService(this.logger).record(this.simulationRunId, {
                    mqtt_disconnects: 1,
                });
                this.stopPresenceHeartbeat();
                void this.updateRuntimeState('offline');
                if (this.assignment?.role === 'hub') {
                    this.transportCoordinator.onBrokerUnavailable(this);
                }
            });
        });
    }

    private async releaseBrokerConnection(): Promise<void> {
        const client = this.mqttClient;
        this.mqttClient = null;
        this.connectPromise = null;
        if (!client) return;
        await new Promise<void>((resolve, reject) => {
            client.end(false, {}, (error) => error ? reject(error) : resolve());
        });
        getRunMetricsService(this.logger).record(this.simulationRunId, {
            mqtt_disconnects: 1,
        });
    }

    private async refreshSubscriptions(): Promise<void> {
        const client = this.mqttClient;
        if (!client?.connected) return;
        const desiredTopics = [this.controlTopic(), this.topologyTopic()];
        if (this.assignment?.role === 'hub') desiredTopics.push(this.hubControlTopic());
        await new Promise<void>((resolve, reject) => {
            client.subscribe(desiredTopics, { qos: 1 }, (error) => (
                error ? reject(error) : resolve()
            ));
        });
        if (this.assignment?.role !== 'hub') {
            await new Promise<void>((resolve) => {
                client.unsubscribe(this.hubControlTopic(), () => resolve());
            });
        }
    }

    private controlTopic(): string {
        return resolveMqttTopic(env.MQTT_CONTROL_TOPIC, this.mac);
    }

    private hubControlTopic(): string {
        return resolveMqttTopic(env.MQTT_HUB_CONTROL_TOPIC, this.mac);
    }

    private topologyTopic(): string {
        return resolveMqttTopic(env.MQTT_TOPOLOGY_TOPIC, this.mac);
    }

    private startTelemetry(): void {
        getTelemetryScheduler().register({
            deviceId: this.mac,
            runId: this.simulationRunId,
            intervalMs: this.intervalMs,
            jitterPercent: this.telemetryJitterPercent,
            initialDelayMs: startupDelayMs(this.startupRampMs, this.intervalMs),
            publish: async () => {
                if (!this.isPaused && this.connected) {
                    await this.serializeStateMutation(() => this.publishTelemetry(true));
                }
            },
        });
    }

    private stopTelemetry(): void {
        getTelemetryScheduler().unregister(this.mac);
    }

    private startPresenceHeartbeat(): void {
        registerPresenceHeartbeat(this.mac, this.simulationRunId, async () => {
            if (this.awaitingClaim) {
                if (this.brokerConnected && this.networkFingerprint) await this.publishPresence('heartbeat');
                return;
            }
            if (!this.connected) return;
            await this.publishPresence('heartbeat');
        });
    }

    private stopPresenceHeartbeat(): void {
        unregisterPresenceHeartbeat(this.mac);
    }

    private setOnlineDiagnostic(online: boolean): void {
        const system = this.state.diagnostics.system;
        if (!system || system.online === online) return;
        system.online = online;
        this.state.state_version += 1;
    }

    private async publishTelemetry(evolve: boolean): Promise<void> {
        if (!this.connected) return;
        if (this.isPublishing) {
            // A physical state change, operation or credential update must not
            // disappear when it overlaps the scheduler's in-flight publish.
            // Coalesce repeated immediate requests; the follow-up packet reads
            // the latest complete state after the current packet finishes.
            if (!evolve) this.pendingImmediateTelemetry = true;
            return;
        }
        this.isPublishing = true;
        try {
            const product = this.product;
            if (evolve) await this.advanceEnvironment(Date.now());
            if (this.irrigationSession) {
                await this.applyIrrigationTransition(advanceIrrigation(this.state, this.irrigationSession, product), false);
            }
            this.setOnlineDiagnostic(true);
            const nextSeq = await this.reserveNextSequence();
            const timestamp = new Date();
            const instances = Object.fromEntries(
                Object.entries(this.state.instances).map(([instanceId, envelope]) => [
                    instanceId,
                    { reported: envelope.reported },
                ]),
            );
            const payload = {
                schema: 'device.telemetry.v2',
                event_id: `${this.mac}:${nextSeq}`,
                device_id: this.mac,
                product_id: product.product_id,
                catalog_revision: product.catalog_revision,
                state_version: this.state.state_version,
                seq: nextSeq,
                observed_at: timestamp.toISOString(),
                instances,
                diagnostics: this.state.diagnostics,
                trace_id: crypto.randomUUID(),
            };
            const serializedPayload = JSON.stringify(payload);
            await this.transportCoordinator.publishDeviceMessage(this, 'telemetry', payload);

            this.lastTelemetryAt = timestamp;
            this.lastPacket = payload;
            getRunMetricsService(this.logger).record(this.simulationRunId, {
                telemetry_published: 1,
                telemetry_bytes: Buffer.byteLength(serializedPayload),
            });
            await this.persistRegistryState(timestamp);
        } catch (error) {
            this.logger.error({ err: error }, 'Failed to publish virtual device telemetry');
            getRunMetricsService(this.logger).record(this.simulationRunId, {
                telemetry_failed: 1,
            });
        } finally {
            this.isPublishing = false;
            if (this.pendingImmediateTelemetry) {
                this.pendingImmediateTelemetry = false;
                await this.publishTelemetry(false);
            }
        }
    }

    private async handleOperation(rawPayload: Buffer, originMac: string): Promise<void> {
        let operation: DeviceOperation | null = null;
        let routeValidated = false;
        let operationApplied = false;
        getRunMetricsService(this.logger).record(this.simulationRunId, {
            operations_received: 1,
        });
        try {
            operation = parseDeviceOperation(JSON.parse(rawPayload.toString()) as unknown);
            const product = this.product;
            if (operation.target_device_id !== this.mac) {
                throw new Error('Operation target does not match this virtual device');
            }
            if (
                operation.product_id !== product.product_id
                || operation.catalog_revision !== product.catalog_revision
            ) {
                throw new Error('Operation Product contract does not match device firmware');
            }
            if (!operationRouteMatchesAssignment(
                operation.route,
                this.assignment,
                this.mac,
                this.effectiveTransportMode === 'direct'
                    ? undefined
                    : this.effectiveTransportMode,
            )) {
                throw new Error('Operation route does not match the current topology assignment');
            }
            if (operation.route.mode === 'relay' && originMac !== this.assignment?.active_hub_mac) {
                throw new Error('Relayed operation did not originate from the active Hub');
            }
            if (operation.route.mode !== 'relay' && originMac !== this.mac) {
                throw new Error('Direct operation origin does not match this device');
            }
            routeValidated = true;

            const previous = this.getOperationResult(operation.operation_id);
            if (previous) {
                await this.publishOperationAck(
                    operation.operation_id,
                    previous.status,
                    operation.route,
                    previous.reasonCode,
                    previous.details,
                );
                return;
            }

            const cameraOutcome = this.camera
                ? await this.camera.handleOperation(operation)
                : cameraOperationOutcome(product, operation);
            let entranceDetails: Record<string, unknown> | undefined;
            const roofMotion = roofMotionPlanForOperation(product, operation, this.state);
            const sirenPlan = sirenTimerPlanForOperation(product, operation);
            const sirenResumeInstance = sirenResumeInstanceForOperation(product, operation);
            assertSirenOperationAllowed(this.state, sirenPlan);
            const rainProtection = automaticRainClosePlan(product, this.state);
            if (roofMotion?.movingState === 'opening' && rainProtection) {
                throw new DeviceOperationRejection('RAIN_PROTECTION_ACTIVE', 'Automatic rain protection prevents opening the roof');
            }
            const operationInstance = product.capability_instances.find(
                (instance) => instance.instance_id === operation?.instance_id,
            );
            const irrigation = this.irrigationSession
                ? irrigationOperation(this.state, this.irrigationSession, product, operation)
                : null;
            const incident = irrigation ? null : hazardIncidentOperation(this.state, product, operation);
            if (irrigation) {
                await this.applyIrrigationTransition(irrigation, false);
            } else if (incident) {
                this.state = incident.state;
                for (const event of incident.events) await this.emitDeviceEvent(event);
            } else if (
                this.entranceSession
                && operationInstance?.capability_id === 'door_lock'
                && (operation.operation_name === 'lock' || operation.operation_name === 'unlock')
            ) {
                if (operation.operation_name === 'unlock' && this.remoteUnlockNeedsPin()) {
                    // Like the keypad: the attempt counts (and may lock the
                    // PIN out) even when the door does not open.
                    const check = checkRemotePin(
                        this.state,
                        this.entranceSession,
                        product,
                        this.accessPin,
                        await this.openAccessProof(operation),
                    );
                    await this.applyEntranceTransition(check.transition, !check.granted);
                    if (!check.granted) {
                        throw new DeviceOperationRejection(
                            check.reason_code!,
                            `Remote unlock refused: ${check.reason_code}`,
                            check.details,
                        );
                    }
                }
                const entrance = beginRemoteLockOperation(
                    this.state,
                    this.entranceSession!,
                    product,
                    operation.operation_name,
                );
                await this.applyEntranceTransition(entrance, false, false);
                if (entrance.timer) {
                    if (!['servo_lock', 'servo_unlock'].includes(entrance.timer.kind)) {
                        throw new Error('Door-lock operation produced an invalid completion timer');
                    }
                    await new Promise<void>((resolve) => {
                        setTimeout(resolve, entrance.timer!.delay_ms);
                    });
                    if (!this.entranceSession) {
                        throw new Error('Entrance controller session disappeared during operation');
                    }
                    const completed = handleEntranceTimer(
                        this.state,
                        this.entranceSession,
                        product,
                        entrance.timer.kind,
                    );
                    await this.applyEntranceTransition(completed, false);
                    const finalLockState = this.state.instances[operation.instance_id]
                        ?.reported?.lock_state;
                    const expectedState = operation.operation_name === 'lock'
                        ? 'locked'
                        : 'unlocked';
                    if (finalLockState !== expectedState) {
                        throw new Error(`Door-lock actuator did not reach '${expectedState}'`);
                    }
                }
                if (operation.operation_name === 'unlock' && this.entranceSession?.phase === 'unlocked_wait_open') {
                    entranceDetails = { relock_after_seconds: ENTRANCE_UNLOCK_WAIT_MS / 1000 };
                }
            } else {
                this.state = applyOperationToState(this.state, product, operation);
            }
            if (sirenPlan) this.state = beginSirenTimer(this.state, sirenPlan, false);
            if (sirenResumeInstance) {
                this.cancelSirenTimer();
                this.state = resumeSiren(this.state, sirenResumeInstance, false);
            }
            if (roofMotion && !roofMotion.shouldMove) {
                // Repeating an already-satisfied idempotent command must not make
                // the virtual roof appear to move again.
                this.state = completeRoofMotion(this.state, roofMotion);
            }
            let scheduledMotion = roofMotion;
            const automaticClose = automaticRainClosePlan(product, this.state);
            if (!roofMotion && automaticClose?.shouldMove) {
                this.state = beginRoofMotion(this.state, automaticClose);
                scheduledMotion = automaticClose;
            }
            await this.persistRegistryState(new Date(), true);
            if (this.irrigationSession) {
                await this.applyIrrigationTransition(advanceIrrigation(this.state, this.irrigationSession, product), false);
            }
            if (scheduledMotion) this.scheduleRoofMotion(scheduledMotion);
            if (sirenPlan) this.scheduleSirenTimer(sirenPlan);
            const details = cameraOutcome?.details ?? entranceDetails;
            this.storeOperationResult(operation.operation_id, { status: 'succeeded', details });
            operationApplied = true;
            getRunMetricsService(this.logger).record(this.simulationRunId, {
                operations_applied: 1,
            });
            await this.publishOperationAck(
                operation.operation_id,
                'succeeded',
                operation.route,
                undefined,
                details,
            );
            await recordSimulatorEvent({
                type: 'device.operation_applied',
                severity: 'info',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: `Applied operation ${operation.operation_name}`,
                data: {
                    operation_id: operation.operation_id,
                    instance_id: operation.instance_id,
                    operation_name: operation.operation_name,
                    input: operation.input,
                    route: operation.route,
                },
            });
            await this.publishTelemetry(false);
        } catch (error) {
            const message = error instanceof Error ? error.message : String(error);
            if (operationApplied && operation) {
                this.logger.warn(
                    { err: error, operationId: operation.operation_id },
                    'Operation was applied but its success ACK could not be published',
                );
                await recordSimulatorEvent({
                    type: 'device.operation_ack_failed',
                    severity: 'warning',
                    run_id: this.simulationRunId,
                    mac: this.mac,
                    message: 'Operation was applied but its success ACK could not be published',
                    data: {
                        operation_id: operation.operation_id,
                        operation_name: operation.operation_name,
                        error: message,
                    },
                }).catch(() => undefined);
                return;
            }

            this.logger.warn({ err: error }, 'Rejected virtual device operation');
            getRunMetricsService(this.logger).record(this.simulationRunId, {
                operations_rejected: 1,
            });
            if (operation && routeValidated) {
                const reasonCode = error instanceof DeviceOperationRejection
                    ? error.reasonCode
                    : 'DEVICE_OPERATION_REJECTED';
                const details = {
                    message: message.slice(0, 500),
                    ...(error instanceof DeviceOperationRejection ? error.details : {}),
                };
                this.storeOperationResult(operation.operation_id, {
                    status: 'rejected',
                    reasonCode,
                    details,
                });
                try {
                    await this.publishOperationAck(
                        operation.operation_id,
                        'rejected',
                        operation.route,
                        reasonCode,
                        details,
                    );
                } catch (ackError) {
                    this.logger.warn(
                        { err: ackError, operationId: operation.operation_id },
                        'Could not publish operation rejection ACK',
                    );
                }
            }
            await recordSimulatorEvent({
                type: 'device.operation_rejected',
                severity: 'warning',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: 'Virtual device rejected an operation',
                data: {
                    operation_id: operation?.operation_id,
                    instance_id: operation?.instance_id,
                    operation_name: operation?.operation_name,
                    input: operation?.input,
                    reason_code: error instanceof DeviceOperationRejection ? error.reasonCode : 'DEVICE_OPERATION_REJECTED',
                    error: message,
                },
            }).catch(() => undefined);
        }
    }

    private async handleControlMessage(rawPayload: Buffer, originMac: string): Promise<void> {
        let message: unknown;
        try {
            message = JSON.parse(rawPayload.toString());
        } catch {
            this.logger.warn('Rejected control payload that is not valid JSON');
            return;
        }
        if (
            message
            && typeof message === 'object'
            && !Array.isArray(message)
            && (message as Record<string, unknown>).schema === 'device.credential.v2'
        ) {
            await this.handleCredential(message as Record<string, unknown>, originMac);
            return;
        }
        await this.handleOperation(rawPayload, originMac);
    }

    /** A door of this Product checks the PIN on a remote unlock (its PIN is verified on the device). */
    private remoteUnlockNeedsPin(): boolean {
        return this.product.capability_instances.some((instance) => (
            instance.credentials ?? []
        ).some((credential) => credential.kind === 'pin' && credential.verification_authority === 'device_firmware'));
    }

    /**
     * The PIN in the operation's access proof, opened with this device's
     * credential key; null when none was sent. A proof made for another
     * operation, device or action is refused (no replay).
     */
    private async openAccessProof(operation: DeviceOperation): Promise<string | null> {
        const envelope = operation.context.access_proof;
        if (envelope === undefined || envelope === null) return null;
        let pin: string | null;
        try {
            pin = pinFromAccessProof(openSealedEnvelope(await this.credentialPrivateKey(), envelope), {
                operation_id: operation.operation_id,
                device_id: this.mac,
                instance_id: operation.instance_id,
                operation_name: operation.operation_name,
            });
        } catch {
            throw new DeviceOperationRejection('DEVICE_PIN_PROOF_INVALID', 'The access proof cannot be opened');
        }
        if (pin === null) {
            throw new DeviceOperationRejection('DEVICE_PIN_PROOF_INVALID', 'The access proof was made for another operation');
        }
        return pin;
    }

    /** The factory credential key of this virtual device (kept encrypted in the registry). */
    private async credentialPrivateKey(): Promise<string> {
        const registry = await getMongoDb().collection<SimulatedDeviceRecord>('simulated_devices')
            .findOne({ mac: this.mac });
        if (!registry?.credential_private_key) throw new Error('Device credential key is unavailable');
        return decrypt(
            registry.credential_private_key.iv,
            registry.credential_private_key.encrypted,
            registry.credential_private_key.authTag,
        );
    }

    private async handleCredential(
        message: Record<string, unknown>,
        originMac: string,
    ): Promise<void> {
        const jobId = String(message.job_id || '');
        const route = message.route as OperationRoute;
        let routeValidated = false;
        try {
            if (!/^[0-9a-f-]{36}$/i.test(jobId)) throw new Error('Credential job ID is invalid');
            const target = String(message.target_device_id || '').trim().toUpperCase();
            const instanceId = String(message.instance_id || '');
            const credentialName = String(message.credential_name || '');
            if (target !== this.mac) throw new Error('Credential target does not match device');
            if (
                String(message.product_id || '') !== this.product.product_id
                || Number(message.catalog_revision) !== this.product.catalog_revision
            ) {
                throw new Error('Credential Product identity does not match device contract');
            }
            if (String(message.action || '') !== 'replace') {
                throw new Error('Credential action is not supported');
            }
            if (!/^[a-z][a-z0-9_]+$/.test(instanceId) || !/^[a-z][a-z0-9_]+$/.test(credentialName)) {
                throw new Error('Credential identity is invalid');
            }
            const credentialDefinition = this.product.capability_instances
                .find((instance) => instance.instance_id === instanceId)
                ?.credentials?.find((credential) => credential.id === credentialName);
            if (!credentialDefinition) {
                throw new Error('Credential is not declared by the pinned Product contract');
            }
            if (!operationRouteMatchesAssignment(
                route,
                this.assignment,
                this.mac,
                this.effectiveTransportMode === 'direct'
                    ? undefined
                    : this.effectiveTransportMode,
            )) {
                throw new Error('Credential route does not match topology');
            }
            if (route.mode === 'relay' && originMac !== this.assignment?.active_hub_mac) {
                throw new Error('Relayed credential did not originate from active Hub');
            }
            if (route.mode !== 'relay' && originMac !== this.mac) {
                throw new Error('Direct credential origin does not match device');
            }
            routeValidated = true;
            const material = openSealedEnvelope(await this.credentialPrivateKey(), message.encrypted_envelope);
            if (
                material.job_id !== jobId
                || material.instance_id !== instanceId
                || material.credential_name !== credentialName
                || typeof material.material !== 'string'
            ) {
                throw new Error('Credential envelope content is inconsistent');
            }
            const isEntrancePin = this.product.product_id === 'prod_entrance_controller'
                && instanceId === 'pin_auth'
                && credentialName === 'pin';
            if (isEntrancePin && !/^\d{6}$/.test(material.material)) {
                throw new Error('Entrance PIN must contain exactly six digits');
            }
            const digest = crypto.createHash('sha256').update(material.material).digest('hex');
            const digestPath = `secure_credential_digests.${instanceId}.${credentialName}`;
            const accessPin = isEntrancePin ? encrypt(material.material) : undefined;
            await getMongoDb().collection<SimulatedDeviceRecord>('simulated_devices').updateOne(
                { mac: this.mac },
                {
                    $set: {
                        [digestPath]: digest,
                        ...(accessPin ? { access_pin: accessPin } : {}),
                        updated_at: new Date(),
                    },
                },
            );
            if (isEntrancePin) this.accessPin = material.material;
            const reported = this.state.instances[instanceId]?.reported;
            const configuredProperty = `${credentialName}_configured`;
            if (reported && Object.prototype.hasOwnProperty.call(reported, configuredProperty)) {
                reported[configuredProperty] = true;
                await this.persistRegistryState(new Date(), true);
            }
            await this.publishCredentialAck(jobId, 'succeeded', route);
            await this.publishTelemetry(false);
        } catch (error) {
            const reason = error instanceof Error ? error.message : String(error);
            this.logger.warn({ err: error, jobId }, 'Rejected virtual device credential');
            if (routeValidated) {
                await this.publishCredentialAck(
                    jobId,
                    'rejected',
                    route,
                    'DEVICE_CREDENTIAL_REJECTED',
                ).catch(() => undefined);
            }
            await recordSimulatorEvent({
                type: 'device.credential_rejected',
                severity: 'warning',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: 'Virtual device rejected a credential envelope',
                data: { job_id: jobId, error: reason.slice(0, 500) },
            }).catch(() => undefined);
        }
    }

    private async publishCredentialAck(
        jobId: string,
        status: 'succeeded' | 'rejected',
        route: OperationRoute,
        reasonCode?: string,
    ): Promise<void> {
        await this.transportCoordinator.publishDeviceMessage(
            this,
            'operation_ack',
            {
                schema: 'device.credential.ack.v2',
                job_id: jobId,
                device_id: this.mac,
                status,
                observed_at: new Date().toISOString(),
                ...(reasonCode ? { reason_code: reasonCode } : {}),
            },
            route,
        );
    }

    private async publishOperationAck(
        operationId: string,
        status: 'succeeded' | 'rejected',
        route: OperationRoute,
        reasonCode?: string,
        details?: Record<string, unknown>,
    ): Promise<void> {
        const payload = {
            schema: 'device.operation.ack.v2',
            operation_id: operationId,
            device_id: this.mac,
            status,
            observed_at: new Date().toISOString(),
            ...(reasonCode ? { reason_code: reasonCode } : {}),
            ...(details ? { details } : {}),
        };
        try {
            await this.transportCoordinator.publishDeviceMessage(
                this,
                'operation_ack',
                payload,
                route,
            );
            getRunMetricsService(this.logger).record(this.simulationRunId, {
                acks_published: 1,
            });
        } catch (error) {
            getRunMetricsService(this.logger).record(this.simulationRunId, {
                acks_failed: 1,
            });
            throw error;
        }
    }

    private async publishPresence(status: 'online' | 'offline' | 'heartbeat'): Promise<void> {
        await this.transportCoordinator.publishDeviceMessage(this, 'presence', {
            schema: 'device.presence.v2',
            device_id: this.mac,
            product_id: this.product.product_id,
            catalog_revision: this.product.catalog_revision,
            status,
            ...(this.networkFingerprint ? { network_fingerprint: this.networkFingerprint } : {}),
            observed_at: new Date().toISOString(),
        });
    }

    private async publishTopologyReadyAck(): Promise<void> {
        const assignment = this.assignment;
        if (
            !assignment
            || assignment.role !== 'hub'
            || assignment.topology_state !== 'electing'
            || !this.mqttClient?.connected
        ) {
            return;
        }
        const ackKey = `${assignment.network_id}:${assignment.topology_epoch}`;
        if (this.lastTopologyAckKey === ackKey) return;
        await this.publishBrokerMessage('topology_ack', {
            schema: 'device.topology.ack.v2',
            device_id: this.mac,
            network_id: assignment.network_id,
            topology_epoch: assignment.topology_epoch,
            status: 'ready',
            observed_at: new Date().toISOString(),
        });
        this.lastTopologyAckKey = ackKey;
    }

    private getOperationResult(operationId: string): OperationResult | undefined {
        const result = this.operationResults.get(operationId);
        if (!result) return undefined;
        if (result.expiresAt <= Date.now()) {
            this.operationResults.delete(operationId);
            return undefined;
        }
        return result;
    }

    private storeOperationResult(
        operationId: string,
        result: Omit<OperationResult, 'expiresAt'>,
    ): void {
        const now = Date.now();
        for (const [id, existing] of this.operationResults) {
            if (existing.expiresAt <= now) this.operationResults.delete(id);
        }
        while (this.operationResults.size >= 1000) {
            const oldest = this.operationResults.keys().next().value as string | undefined;
            if (!oldest) break;
            this.operationResults.delete(oldest);
        }
        this.operationResults.set(operationId, {
            ...result,
            expiresAt: now + env.OPERATION_DEDUP_TTL_MS,
        });
    }

    private cancelRoofMotion(): void {
        if (!this.roofMotionTimer) return;
        clearTimeout(this.roofMotionTimer);
        this.roofMotionTimer = null;
    }

    private scheduleIrrigationTick(): void {
        if (this.disposed || !this.irrigationSession) return;
        this.irrigationTimer = setTimeout(() => {
            this.irrigationTimer = null;
            void this.serializeStateMutation(async () => {
                if (this.disposed || !this.irrigationSession) return;
                // While the pump runs the firmware reads the soil and the tank every second.
                if (this.pumpRunning()) await this.advanceEnvironment(Date.now());
                const next = advanceIrrigation(this.state, this.irrigationSession, this.product);
                next.events.unshift(...this.pendingIrrigationEvents);
                this.pendingIrrigationEvents = [];
                await this.applyIrrigationTransition(next);
            }).catch(error => this.logger.error({ err: error }, 'Virtual irrigation tick failed'))
                .finally(() => this.scheduleIrrigationTick());
        }, 1000);
        this.irrigationTimer.unref();
    }

    private async applyIrrigationTransition(next: IrrigationTransition, publish = true): Promise<void> {
        // Water pumped until this instant belongs to the old pump state.
        if (this.pumpRunning(next.state) !== this.pumpRunning()) {
            this.environment.step(Date.now(), { pumpRunning: this.pumpRunning() });
        }
        const changed = next.state.state_version !== this.state.state_version || next.events.length > 0;
        this.state = next.state;
        this.irrigationSession = next.session;
        if (!changed) return;
        await this.persistRegistryState(new Date(), next.events.length > 0);
        for (const event of next.events) await this.emitDeviceEvent(event);
        if (publish && !this.isPaused && this.connected) await this.publishTelemetry(false);
    }

    private resumeRoofMotionFromState(): void {
        if (this.disposed || this.roofMotionTimer) return;
        const plan = pendingRoofMotionFromState(this.product, this.state);
        if (plan) this.scheduleRoofMotion(plan);
    }

    private scheduleRoofMotion(plan?: RoofMotionPlan): void {
        if (!plan) return;
        this.cancelRoofMotion();
        if (!plan.shouldMove || this.disposed) return;
        this.roofMotionTimer = setTimeout(() => {
            this.roofMotionTimer = null;
            void this.serializeStateMutation(() => this.completeScheduledRoofMotion(plan));
        }, SIMULATED_ROOF_MOTION_DURATION_MS);
        this.roofMotionTimer.unref();
    }

    private async completeScheduledRoofMotion(plan: RoofMotionPlan): Promise<void> {
        if (this.disposed) return;
        const next = completeRoofMotion(this.state, plan);
        if (next === this.state) return;
        this.state = next;
        try {
            await this.persistRegistryState(new Date(), true);
            if (!this.isPaused && this.connected) await this.publishTelemetry(false);
            await recordSimulatorEvent({
                type: 'device.roof_motion_completed',
                severity: 'info',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: `Virtual roof reached ${plan.finalState}`,
                data: {
                    instance_id: plan.instanceId,
                    movement: plan.finalState,
                    duration_ms: SIMULATED_ROOF_MOTION_DURATION_MS,
                },
            }).catch((error) => this.logger.warn(
                { err: error, finalState: plan.finalState },
                'Could not record virtual roof completion event',
            ));
        } catch (error) {
            this.logger.error(
                { err: error, finalState: plan.finalState },
                'Failed to persist completed virtual roof motion',
            );
        }
    }

    private cancelSirenTimer(): void {
        if (!this.sirenTimer) return;
        clearTimeout(this.sirenTimer);
        this.sirenTimer = null;
    }

    private resumeSirenTimerFromState(): void {
        if (this.disposed || this.sirenTimer) return;
        const plan = pendingSirenTimerFromState(this.product, this.state);
        if (plan) this.scheduleSirenTimer(plan);
    }

    private scheduleSirenTimer(plan: SirenTimerPlan): void {
        this.cancelSirenTimer();
        if (this.disposed) return;
        const delayMs = Math.max(0, plan.deadlineMs - Date.now());
        this.sirenTimer = setTimeout(() => {
            this.sirenTimer = null;
            void this.serializeStateMutation(() => this.completeScheduledSirenTimer(plan));
        }, delayMs);
        this.sirenTimer.unref();
    }

    private async completeScheduledSirenTimer(plan: SirenTimerPlan): Promise<void> {
        if (this.disposed) return;
        const next = completeSirenTimer(this.state, plan);
        if (next === this.state) return;
        this.state = next;
        try {
            await this.persistRegistryState(new Date(), true);
            if (!this.isPaused && this.connected) await this.publishTelemetry(false);
            await recordSimulatorEvent({
                type: plan.mode === 'mute'
                    ? 'device.siren_mute_expired'
                    : 'device.siren_test_completed',
                severity: 'info',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: plan.mode === 'mute'
                    ? 'Virtual siren mute period expired'
                    : 'Virtual siren test completed',
                data: {
                    instance_id: plan.instanceId,
                    audible_state: this.state.instances[plan.instanceId]?.reported.audible_state,
                    hazard_active: this.state.instances.hazard?.reported.risk_level,
                },
            }).catch((error) => this.logger.warn(
                { err: error, sirenMode: plan.mode },
                'Could not record virtual siren timer completion event',
            ));
        } catch (error) {
            this.logger.error(
                { err: error, sirenMode: plan.mode },
                'Failed to persist completed virtual siren timer',
            );
        }
    }

    private cancelEntranceTimer(): void {
        if (this.entranceTimer) clearTimeout(this.entranceTimer);
        this.entranceTimer = null;
    }

    private scheduleEntranceTimer(kind: EntranceTimerKind, delayMs: number): void {
        this.cancelEntranceTimer();
        this.entranceTimer = setTimeout(() => {
            this.entranceTimer = null;
            void this.serializeStateMutation(async () => {
                if (!this.entranceSession) return;
                const next = handleEntranceTimer(
                    this.state,
                    this.entranceSession,
                    this.product,
                    kind,
                );
                await this.applyEntranceTransition(next);
            }).catch((error) => this.logger.error(
                { err: error, timerKind: kind },
                'Virtual entrance-controller timer failed',
            ));
        }, delayMs);
        this.entranceTimer.unref();
    }

    private async applyEntranceTransition(
        next: EntranceTransition,
        publishTelemetry = true,
        scheduleTimer = true,
    ): Promise<void> {
        const hasWork = next.cancel_timer || Boolean(next.timer) || next.events.length > 0
            || next.state.state_version !== this.state.state_version;
        if (!hasWork) return;
        this.state = next.state;
        this.entranceSession = next.session;
        if (next.cancel_timer) this.cancelEntranceTimer();
        if (next.timer && scheduleTimer) {
            this.scheduleEntranceTimer(next.timer.kind, next.timer.delay_ms);
        }
        await this.persistRegistryState(new Date(), true);
        for (const event of next.events) await this.emitDeviceEvent(event);
        if (publishTelemetry && !this.isPaused && this.connected) {
            await this.publishTelemetry(false);
        }
    }

    private async emitDeviceEvent(
        draft: DeviceEventDraft,
        occurredAt = new Date(),
    ): Promise<void> {
        // An unclaimed device has no owner to report to; nothing is queued for
        // whoever claims it later.
        if (this.awaitingClaim) return;
        const nextSeq = await this.reserveNextSequence();
        const payload = {
            schema: 'device.event.v2',
            event_id: `${this.mac}:event:${nextSeq}`,
            device_id: this.mac,
            product_id: this.product.product_id,
            catalog_revision: this.product.catalog_revision,
            seq: nextSeq,
            instance_id: draft.instance_id,
            event_name: draft.event_name,
            data: draft.data,
            occurred_at: occurredAt.toISOString(),
            device_uptime_ms: Math.max(0, Date.now() - this.environment.bootedAt),
            trace_id: crypto.randomUUID(),
        };
        this.scenario?.onEvent(draft.event_name, draft.data, payload.event_id);
        if (!this.connected) {
            await this.queueDeviceEvent(payload);
            return;
        }
        try {
            await this.transportCoordinator.publishDeviceMessage(this, 'device_event', payload);
        } catch (error) {
            await this.queueDeviceEvent(payload);
            this.logger.warn(
                { err: error, eventName: draft.event_name },
                'Virtual device event persisted in the local outbox for retry',
            );
        }
    }

    private async flushPendingDeviceEvents(): Promise<void> {
        const registry = await getMongoDb()
            .collection<SimulatedDeviceRecord>('simulated_devices')
            .findOne(
                { mac: this.mac },
                { projection: { pending_device_events: 1 } },
            );
        for (const pending of registry?.pending_device_events || []) {
            if (!this.connected) return;
            try {
                await this.transportCoordinator.publishDeviceMessage(
                    this,
                    'device_event',
                    pending,
                );
                await getMongoDb()
                    .collection<SimulatedDeviceRecord>('simulated_devices')
                    .updateOne(
                        { mac: this.mac },
                        { $pull: { pending_device_events: { event_id: pending.event_id } } },
                    );
            } catch (error) {
                this.logger.warn(
                    { err: error, eventId: pending.event_id },
                    'Virtual device event outbox flush paused',
                );
                return;
            }
        }
    }

    private async queueDeviceEvent(payload: Record<string, unknown> & { event_id: string }): Promise<void> {
        await getMongoDb()
            .collection<SimulatedDeviceRecord>('simulated_devices')
            .updateOne(
                { mac: this.mac },
                {
                    $push: {
                        pending_device_events: {
                            $each: [payload],
                            $slice: -100,
                        },
                    },
                    $set: { updated_at: new Date() },
                },
            );
    }

    private serializeStateMutation<T>(action: () => Promise<T>): Promise<T> {
        const result = this.stateMutationQueue.then(action, action);
        this.stateMutationQueue = result.then(
            () => undefined,
            () => undefined,
        );
        return result;
    }

    /**
     * Registry copy of the device state, for restart recovery and the
     * dashboard. Telemetry only marks it dirty (batched by RegistryWriter);
     * manual actions (`force`) write it through immediately.
     */
    private async persistRegistryState(timestamp: Date, force = false): Promise<void> {
        const fields = {
            state_snapshot: this.state,
            ...(this.irrigationSession ? { irrigation_session: this.irrigationSession } : {}),
            ...(this.lastTelemetryAt ? { last_telemetry: this.lastTelemetryAt } : {}),
            runtime_state: this.isPaused
                ? 'paused' as const
                : this.awaitingClaim
                    ? (this.brokerConnected ? 'awaiting_claim' as const : 'offline' as const)
                    : this.connected ? 'online' as const : 'offline' as const,
            transport_mode: this.effectiveTransportMode === 'direct'
                ? undefined
                : this.effectiveTransportMode,
            updated_at: timestamp,
        };
        if (force) await getRegistryWriter().writeNow(this.mac, fields);
        else getRegistryWriter().defer(this.mac, fields);
    }

    /**
     * Message sequence numbers are leased from the registry in blocks, like
     * firmware that checkpoints its counter to flash: one MongoDB write per
     * SEQUENCE_LEASE_SIZE messages instead of one per message. A crash skips
     * the rest of the lease (a gap the backend only logs); a clean stop
     * returns it.
     */
    private async reserveNextSequence(): Promise<number> {
        if (this.seq >= this.seqLeaseEnd) {
            this.seqLease ||= this.extendSequenceLease().finally(() => {
                this.seqLease = null;
            });
            await this.seqLease;
        }
        this.seq += 1;
        return this.seq;
    }

    private async extendSequenceLease(): Promise<void> {
        const updated = await getMongoDb()
            .collection<SimulatedDeviceRecord>('simulated_devices')
            .findOneAndUpdate(
                { mac: this.mac },
                { $inc: { seq: env.SEQUENCE_LEASE_SIZE } },
                { returnDocument: 'after', projection: { seq: 1 } },
            );
        if (!updated || !Number.isSafeInteger(updated.seq)) {
            throw new Error(`Could not reserve telemetry sequence for ${this.mac}`);
        }
        this.seqLeaseEnd = updated.seq;
        this.seq = Math.max(this.seq, updated.seq - env.SEQUENCE_LEASE_SIZE);
    }

    /** Gives the unused part of the lease back so a clean restart has no gap. */
    private async releaseSequenceLease(): Promise<void> {
        if (this.seqLeaseEnd === 0 || this.seq >= this.seqLeaseEnd) return;
        await getMongoDb().collection<SimulatedDeviceRecord>('simulated_devices').updateOne(
            { mac: this.mac, seq: this.seqLeaseEnd },
            { $set: { seq: this.seq } },
        );
        this.seqLeaseEnd = this.seq;
    }

    private async updateRuntimeState(
        state: SimulatedDeviceRecord['runtime_state'],
    ): Promise<void> {
        getRegistryWriter().defer(this.mac, { runtime_state: state, updated_at: new Date() });
    }

    /** Publishes firmware-owned camera properties after a camera state change. */
    private syncCameraReported(): void {
        const camera = this.camera;
        if (!camera || this.disposed) return;
        void this.serializeStateMutation(async () => {
            if (this.disposed || !mergeReportedState(this.state, camera.reported())) return;
            this.state.state_version += 1;
            await this.persistRegistryState(new Date(), true);
            if (this.connected && !this.isPaused) await this.publishTelemetry(false);
        }).catch((error) => this.logger.warn({ err: error }, 'Failed to publish virtual camera state'));
    }

    // ── Environment model and virtual sensors (environment/home-model.ts) ──

    private pumpRunning(state: DeviceState = this.state): boolean {
        const pump = this.product.capability_instances.find(instance => instance.capability_id === 'irrigation_pump');
        return pump ? state.instances[pump.instance_id]?.reported.pump_output_state === 'running' : false;
    }

    /** One firmware sample: physics to [nowMs], readings into a new state, risk and events. */
    private computeEnvironment(nowMs: number): { state: DeviceState; events: DeviceEventDraft[] } {
        const usesRain = this.environment.kind === 'roof' || this.environment.kind === 'irrigation';
        this.environment.step(nowMs, {
            weatherRaining: usesRain
                ? getWeatherFeed().rainingNow(this.ownerAccountId, this.environment.region, nowMs)
                : undefined,
            pumpRunning: this.pumpRunning(),
        });
        const uptime = Math.max(0, Math.floor((nowMs - this.environment.bootedAt) / 1000));
        const previous = this.state;
        const next = reconcileHazardSafetyState(
            evolveState(previous, this.product, this.environment, uptime),
            this.product,
            nowMs,
            this.environment.kind === 'hazard' ? this.environment.hazardInputs(nowMs) : undefined,
        );
        return {
            state: next,
            events: [...this.environment.takeEvents(), ...hazardTransitionEvents(previous, next, this.product)],
        };
    }

    private signature(state: DeviceState): string {
        return SIGNATURE_PROPERTIES.map(property => Object.values(state.instances)
            .map(envelope => String(envelope.reported[property] ?? '')).join(',')).join('|');
    }

    /**
     * Samples the sensors now; true when the risk, a sensor status or an event
     * changed, i.e. when the firmware would publish at once.
     */
    private async advanceEnvironment(nowMs = Date.now()): Promise<boolean> {
        const before = this.signature(this.state);
        const { state, events } = this.computeEnvironment(nowMs);
        this.state = state;
        const automaticClose = automaticRainClosePlan(this.product, this.state);
        if (automaticClose?.shouldMove
            && this.state.instances[automaticClose.instanceId]?.reported.movement !== 'closing') {
            this.state = beginRoofMotion(this.state, automaticClose);
            this.scheduleRoofMotion(automaticClose);
        }
        for (const event of events) await this.emitDeviceEvent(event);
        this.scenario?.onSample(this.state, nowMs);
        this.ensureSensorSampling();
        return events.length > 0 || this.signature(this.state) !== before;
    }

    /**
     * The firmware's sensor loop: every 2 s while something changes quickly or
     * a scenario runs, and once at the end of the MQ-2 warm-up; otherwise the
     * telemetry tick samples (slow climate needs nothing faster).
     */
    private ensureSensorSampling(): void {
        if (this.disposed || this.sensorTimer) return;
        const now = Date.now();
        let delay: number | null = null;
        if (this.scenario?.running || this.environment.needsFastSampling(now)) delay = SENSOR_SAMPLE_MS;
        else if (this.environment.kind === 'hazard' && now - this.environment.bootedAt < MQ2.warmUpMs) {
            delay = this.environment.bootedAt + MQ2.warmUpMs - now + 50;
        }
        if (delay === null) return;
        this.sensorTimer = setTimeout(() => {
            this.sensorTimer = null;
            void this.serializeStateMutation(async () => {
                if (this.disposed) return;
                const changed = await this.advanceEnvironment(Date.now());
                await this.persistRegistryState(new Date(), false);
                if (changed && this.connected && !this.isPaused) await this.publishTelemetry(false);
            }).catch(error => this.logger.warn({ err: error }, 'Virtual sensor sample failed'))
                .finally(() => this.ensureSensorSampling());
        }, delay);
        this.sensorTimer.unref();
    }

    /** hazard / irrigation / roof / other: which scenarios fit this device. */
    get environmentKind() {
        return this.environment.kind;
    }

    /** The true environment next to the sensors' readings (for the Console). */
    get environmentSnapshot() {
        return this.environment.snapshot(Date.now());
    }

    /** A physical cause from the Console or a scenario step; the device samples and publishes after it. */
    async applyEnvironmentAction(action: ScenarioAction | { type: 'reset' }): Promise<DeviceState> {
        return this.serializeStateMutation(async () => {
            await this.performEnvironmentAction(action);
            return this.state;
        });
    }

    private async performEnvironmentAction(action: ScenarioAction | { type: 'reset' }): Promise<void> {
        const now = Date.now();
        // Integrate the past with the old causes before changing them.
        this.environment.step(now, { pumpRunning: this.pumpRunning() });
        switch (action.type) {
            case 'intervene':
                this.environment.intervene(action.changes as Partial<Interventions>);
                break;
            case 'soil':
                this.environment.setSoilPercent(action.percent);
                break;
            case 'tank':
                this.environment.setTankPercent(action.percent);
                break;
            case 'reboot':
                this.environment.reboot(now);
                break;
            case 'reset':
                this.environment.resetPhysical(now);
                break;
            case 'mode': {
                const policy = this.product.capability_instances.find(instance => (
                    instance.capability_id === 'irrigation_policy' || instance.capability_id === 'roof_policy'
                ));
                if (!policy) throw new Error('This Product has no automatic mode');
                this.state = patchDeviceState(this.state, this.product, {
                    instances: { [policy.instance_id]: { reported: { control_mode: action.mode } } },
                });
                break;
            }
            case 'pump':
                if (!this.irrigationSession) throw new Error('This virtual device has no irrigation controller');
                await this.applyIrrigationTransition(
                    physicalIrrigation(this.state, this.irrigationSession, this.product, action.action), false);
                break;
            case 'roof_open': {
                const cover = this.product.capability_instances.find(instance => instance.capability_id === 'cover_controller');
                if (!cover) throw new Error('This Product has no roof');
                const plan = roofMotionPlanForOperation(this.product, { instance_id: cover.instance_id, operation_name: 'open' }, this.state);
                if (plan?.shouldMove) {
                    this.state = beginRoofMotion(this.state, plan);
                    this.scheduleRoofMotion(plan);
                }
                break;
            }
        }
        await this.advanceEnvironment(Date.now());
        if (this.irrigationSession) {
            await this.applyIrrigationTransition(advanceIrrigation(this.state, this.irrigationSession, this.product), false);
        }
        await this.persistRegistryState(new Date(), true);
        if (this.connected && !this.isPaused) await this.publishTelemetry(false);
    }

    /** Starts a device scenario (scenarios/catalog.ts), replacing one that runs. */
    async startScenario(scenarioId: string) {
        const definition = findScenario(scenarioId);
        if (!definition) throw new Error('Unknown scenario');
        if (!scenarioProductMatches(definition, this.environment.kind)) {
            throw new Error('This scenario is not for this Product');
        }
        return this.serializeStateMutation(async () => {
            this.scenario?.finish(Date.now(), true);
            await this.performEnvironmentAction({ type: 'reset' });
            const snapshot = this.environment.snapshot(Date.now()) as ReturnType<DeviceEnvironment['snapshot']> & {
                kitchen?: { temperature_c: number; humidity: number; sensor_offsets: { temperature_c: number; humidity: number } };
            };
            const plan = definition.plan({
                kitchenTemperatureC: snapshot.kitchen?.temperature_c ?? 26,
                kitchenHumidity: snapshot.kitchen?.humidity ?? 70,
                dhtOffsetC: snapshot.kitchen?.sensor_offsets.temperature_c ?? 0,
                dhtOffsetRh: snapshot.kitchen?.sensor_offsets.humidity ?? 0,
            });
            const run = new ScenarioRun(definition, plan, {
                mac: this.mac,
                product: this.product,
                applyScenarioAction: action => this.serializeStateMutation(() => this.performEnvironmentAction(action)),
            }, finished => this.onScenarioFinished(finished));
            this.scenario = run;
            this.lastScenario = run;
            run.onSample(this.state);
            run.start();
            this.ensureSensorSampling();
            await recordSimulatorEvent({
                type: 'device.scenario_started',
                severity: 'info',
                run_id: this.simulationRunId,
                mac: this.mac,
                message: `Scenario "${definition.title}" started`,
                data: { scenario_id: definition.id, scenario_run_id: run.id, duration_seconds: plan.duration_seconds },
            }).catch(() => undefined);
            return run.summary();
        });
    }

    stopScenario() {
        const run = this.scenario;
        if (!run) return null;
        run.finish(Date.now(), true);
        return run.summary();
    }

    /** The running (or last) scenario; without its chart points for the Console's live poll. */
    scenarioStatus(withPoints = true) {
        const run = this.scenario ?? this.lastScenario;
        if (!run) return null;
        const summary = run.summary();
        return withPoints ? summary : { ...summary, points: [], point_count: summary.points.length };
    }

    private onScenarioFinished(run: ScenarioRun): void {
        if (this.scenario === run) this.scenario = null;
        const summary = run.summary();
        void recordSimulatorEvent({
            type: 'device.scenario_finished',
            severity: run.status === 'failed' ? 'warning' : 'info',
            run_id: this.simulationRunId,
            mac: this.mac,
            message: `Scenario "${run.definition.title}" ${run.status}`,
            data: {
                scenario_id: run.definition.id,
                scenario_run_id: run.id,
                status: run.status,
                checks: summary.checks.map(check => ({ id: check.id, status: check.status, at_seconds: check.at_seconds })),
            },
        }).catch(() => undefined);
        // The pipeline check: did the backend record the events this device sent?
        if (run.status !== 'stopped' && this.ownerAccountId && run.eventIds.length > 0) {
            const timer = setTimeout(() => {
                void this.verifyScenarioEvents(run).then(result => run.setVerification(result));
            }, 10_000);
            timer.unref();
        }
    }

    private async verifyScenarioEvents(run: ScenarioRun): Promise<SystemVerification> {
        const expected = run.eventIds;
        const base = { checked_at: new Date().toISOString(), events_expected: expected.length };
        try {
            const token = this.ownerAccountId ? await accessTokenFor(this.ownerAccountId) : null;
            if (!token) throw new Error('No session for the device owner');
            const rows = await apiGateway.deviceEvents(token, this.mac, 100) as Array<Record<string, unknown>>;
            const byId = new Map(rows.map(row => [String(row.event_id ?? row._id ?? ''), row]));
            const latencies = expected.flatMap(id => {
                const row = byId.get(id);
                if (!row) return [];
                const received = Date.parse(String(row.received_at ?? ''));
                const occurred = Date.parse(String(row.occurred_at ?? ''));
                return Number.isFinite(received) && Number.isFinite(occurred) ? [Math.max(0, received - occurred)] : [];
            }).sort((a, b) => a - b);
            const missing = expected.filter(id => !byId.has(id));
            return {
                ...base,
                events_found: expected.length - missing.length,
                missing,
                latency_ms: {
                    median: latencies.length ? latencies[Math.floor(latencies.length / 2)] : null,
                    max: latencies.length ? latencies[latencies.length - 1] : null,
                },
            };
        } catch (error) {
            return {
                ...base, events_found: 0, missing: expected, latency_ms: { median: null, max: null },
                error: error instanceof Error ? error.message : String(error),
            };
        }
    }

    async refreshTransportAvailability(): Promise<void> {
        if (
            this.assignment?.transport_mode === 'relay'
            && this.directFallbackOverride
            && this.transportCoordinator.isRelayAvailable(this)
        ) {
            this.directFallbackOverride = false;
            await getMongoDb().collection<SimulatedDeviceRecord>('simulated_devices').updateOne(
                { mac: this.mac },
                {
                    $set: {
                        transport_mode: 'relay',
                        updated_at: new Date(),
                    },
                },
            );
        }
        if (this.desiredOnline) await this.reconcileTransport();
    }
}

/** Writes firmware-owned reported values; returns true when anything changed. */
const mergeReportedState = (
    state: DeviceState,
    reported: Record<string, Record<string, unknown>>,
): boolean => {
    let changed = false;
    for (const [instanceId, values] of Object.entries(reported)) {
        const envelope = state.instances[instanceId];
        if (!envelope) continue;
        for (const [property, value] of Object.entries(values)) {
            if (JSON.stringify(envelope.reported[property]) === JSON.stringify(value)) continue;
            envelope.reported[property] = value;
            changed = true;
        }
    }
    return changed;
};
