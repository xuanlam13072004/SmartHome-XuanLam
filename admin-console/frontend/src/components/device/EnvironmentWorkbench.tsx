import { useCallback, useEffect, useMemo, useState } from 'react'
import {
  applyDeviceEnvironment,
  fetchDeviceEnvironment,
  fetchDeviceScenario,
  fetchScenarios,
  startDeviceScenario,
  stopDeviceScenario,
} from '../../api'
import type {
  CapabilityInstance,
  EnvironmentAction,
  EnvironmentKind,
  EnvironmentSnapshot,
  ScenarioDescription,
  ScenarioStatus,
  SimulatedDevice,
} from '../../types'
import { readError } from '../format'
import { ScenarioChart } from './ScenarioChart'
import { clock } from './scenario-format'

/**
 * "Môi trường & kịch bản": the world around one virtual device (QCVN 02:2022
 * climate of its region, the kitchen, the garden, rain, Wi-Fi) next to what
 * its sensors report, the physical causes the Console can apply, and the
 * test scenarios with their predicted times and automatic checks
 * (docs/architecture/simulator-models.md).
 */
export function EnvironmentWorkbench({
  device,
  instances,
  onStateChanged,
}: {
  device: SimulatedDevice
  instances: CapabilityInstance[]
  onStateChanged: () => void
}) {
  const mac = device.mac
  const [kind, setKind] = useState<EnvironmentKind | null>(null)
  const [environment, setEnvironment] = useState<EnvironmentSnapshot | null>(null)
  const [scenario, setScenario] = useState<ScenarioStatus | null>(null)
  const [catalog, setCatalog] = useState<ScenarioDescription[]>([])
  const [error, setError] = useState('')
  const [unavailable, setUnavailable] = useState('')
  const [busy, setBusy] = useState('')

  const refresh = useCallback(async () => {
    try {
      const result = await fetchDeviceEnvironment(mac)
      setKind(result.kind)
      setEnvironment(result.environment)
      setUnavailable('')
      if (result.scenario) {
        // The chart points come with the full status only.
        setScenario(await fetchDeviceScenario(mac))
      }
    } catch (caught) {
      setUnavailable(readError(caught, 'Thiết bị ảo chưa chạy.'))
    }
  }, [mac])

  useEffect(() => {
    void refresh()
    void fetchScenarios().then(setCatalog).catch(() => undefined)
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') void refresh()
    }, 2000)
    return () => window.clearInterval(timer)
  }, [refresh])

  const apply = async (key: string, action: EnvironmentAction) => {
    setBusy(key)
    try {
      const result = await applyDeviceEnvironment(mac, action)
      setEnvironment(result.environment)
      setError('')
      onStateChanged()
    } catch (caught) {
      setError(readError(caught, 'Thiết bị ảo không nhận tác động này.'))
    } finally {
      setBusy('')
    }
  }

  const start = async (id: string) => {
    setBusy(`scenario-${id}`)
    try {
      setScenario(await startDeviceScenario(mac, id))
      setError('')
      onStateChanged()
    } catch (caught) {
      setError(readError(caught, 'Không chạy được kịch bản.'))
    } finally {
      setBusy('')
    }
  }

  const stop = async () => {
    setBusy('scenario-stop')
    try {
      await stopDeviceScenario(mac)
      setScenario(await fetchDeviceScenario(mac))
    } catch (caught) {
      setError(readError(caught, 'Không dừng được kịch bản.'))
    } finally {
      setBusy('')
    }
  }

  const available = useMemo(
    () => catalog.filter((item) => item.product === 'any' || item.product === kind),
    [catalog, kind],
  )

  if (unavailable && !environment) {
    return (
      <section className="env-workbench">
        <p className="notice notice--warning">
          {unavailable} Kết nối thiết bị (nút phía trên) để mô hình môi trường chạy; khi đó mới xem và tác động được.
        </p>
      </section>
    )
  }
  if (!environment || !kind) return <section className="env-workbench"><div className="registry-skeleton"><span /><span /></div></section>

  const running = scenario?.status === 'running'
  const reading = (capabilityId: string, propertyId: string): unknown => {
    for (const instance of instances) {
      if (instance.capability_id !== capabilityId) continue
      const reported = device.state_snapshot?.instances[instance.instance_id]?.reported
      if (reported && propertyId in reported) return reported[propertyId]
      const diagnostic = device.state_snapshot?.diagnostics[instance.instance_id]
      if (diagnostic && propertyId in diagnostic) return diagnostic[propertyId]
    }
    return undefined
  }

  return (
    <section aria-labelledby="env-title" className="env-workbench">
      <header className="work-panel__heading work-panel__heading--page">
        <div>
          <h3 id="env-title">Môi trường và kịch bản</h3>
          <p>
            Số đo của thiết bị do mô hình môi trường và cảm biến ảo sinh ra, không nhập tay. Muốn đổi số đo thì tạo
            nguyên nhân vật lý (rò gas, có lửa, mưa…) hoặc chạy một kịch bản có kiểm tra tự động.
          </p>
        </div>
        <span className="state-version">{environment.fast_sampling || running ? 'Lấy mẫu mỗi 2 s' : 'Lấy mẫu theo chu kỳ telemetry'}</span>
      </header>

      {error && <p className="notice notice--error" role="alert">{error}</p>}

      <div className="env-grid">
        <ClimateCard environment={environment} showRain={kind === 'irrigation' || kind === 'roof'} />
        {kind === 'hazard' && <KitchenCard environment={environment} reading={reading} />}
        {kind === 'irrigation' && <GardenCard environment={environment} reading={reading} />}
        {kind === 'roof' && <RoofCard environment={environment} reading={reading} />}
      </div>

      <section aria-labelledby="env-actions-title" className="env-actions">
        <header>
          <h4 id="env-actions-title">Tác động vật lý</h4>
          <p>Mỗi tác động là một nguyên nhân thật; số đo thay đổi theo mô hình (độ trễ cảm biến, dải đo, sai số).</p>
        </header>
        {kind === 'hazard' && <HazardActions apply={apply} busy={busy || (running ? 'scenario' : '')} environment={environment} />}
        {(kind === 'irrigation' || kind === 'roof') && (
          <GardenRoofActions apply={apply} busy={busy || (running ? 'scenario' : '')} environment={environment} kind={kind} />
        )}
        <WifiAction apply={apply} busy={busy || (running ? 'scenario' : '')} environment={environment} />
        <div className="env-actions__row">
          <button className="button button--quiet button--compact" disabled={Boolean(busy) || running} onClick={() => void apply('reboot', { type: 'reboot' })} type="button">
            Khởi động lại thiết bị
          </button>
          <button className="button button--quiet button--compact" disabled={Boolean(busy) || running} onClick={() => void apply('reset', { type: 'reset' })} type="button">
            Bỏ mọi tác động (đặt lại môi trường)
          </button>
        </div>
      </section>

      {scenario && (
        <ScenarioResult busy={busy} onRestart={() => void start(scenario.scenario_id)} onStop={() => void stop()} scenario={scenario} />
      )}

      <section aria-labelledby="scenario-list-title" className="scenario-list">
        <header>
          <h4 id="scenario-list-title">Kịch bản kiểm thử</h4>
          <p>
            Mỗi kịch bản là một chuỗi nguyên nhân theo thời gian và những phản ứng firmware phải có, với thời điểm do
            chính mô hình dự tính. Kịch bản chạy thật theo thời gian thực; Simulator khởi động lại thì kịch bản dừng.
          </p>
        </header>
        <ul>
          {available.map((item) => (
            <li className="scenario-card" key={item.id}>
              <div className="scenario-card__head">
                <strong>{item.title}</strong>
                <span className="source-badge">{clock(item.duration_seconds)}</span>
              </div>
              <p>{item.summary}</p>
              <details>
                <summary>Các bước và kết quả mong đợi</summary>
                <ol className="scenario-card__steps">
                  {item.steps.map((step) => <li key={`${step.at_seconds}${step.label}`}><code>{clock(step.at_seconds)}</code> {step.label}</li>)}
                </ol>
                <ul className="scenario-card__checks">
                  {item.checks.map((check) => (
                    <li key={check.id}>
                      {check.label}
                      <small>{check.invariant ? ` · suốt đến ${clock(check.deadline_seconds)}` : check.expected_seconds !== null ? ` · dự kiến ${clock(check.expected_seconds)}, hạn ${clock(check.deadline_seconds)}` : ` · hạn ${clock(check.deadline_seconds)}`}</small>
                    </li>
                  ))}
                </ul>
                <ul className="scenario-card__basis">{item.basis.map((line) => <li key={line}>{line}</li>)}</ul>
              </details>
              <button
                className="button button--primary button--compact"
                disabled={Boolean(busy) || running || device.runtime_state !== 'online'}
                onClick={() => void start(item.id)}
                type="button"
              >
                {busy === `scenario-${item.id}` ? 'Đang chuẩn bị…' : 'Chạy kịch bản'}
              </button>
            </li>
          ))}
        </ul>
        {device.runtime_state !== 'online' && <p className="field-help">Thiết bị phải trực tuyến để kịch bản gửi được telemetry và sự kiện lên hệ thống.</p>}
      </section>
    </section>
  )
}

const yes = (value: boolean) => (value ? 'Có' : 'Không')
const show = (value: unknown, unit = '') => (value === undefined || value === null || value === '' ? '—' : `${String(value)}${unit}`)

function ClimateCard({ environment, showRain }: { environment: EnvironmentSnapshot; showRain: boolean }) {
  const { outdoor, monthly_normals: normals } = environment
  const source = outdoor.rain_source === 'console' ? 'do Console đặt' : outdoor.rain_source === 'gateway' ? 'theo thời tiết Gateway' : 'chưa đọc được thời tiết Gateway'
  return (
    <section className="env-card">
      <h4>Khí hậu nơi ở</h4>
      <p className="env-card__lead">{environment.region_label} · trạm {environment.station} · tháng {environment.month}</p>
      <dl className="env-facts">
        <div><dt>Ngoài trời lúc này</dt><dd>{outdoor.temperature_c}°C · {outdoor.humidity}%RH</dd></div>
        {showRain && <div><dt>Mưa</dt><dd>{yes(outdoor.raining)} <small>({source})</small></dd></div>}
        <div><dt>Chuẩn tháng (QCVN 02:2022)</dt><dd>TB {normals.mean_c}°C · cao {normals.max_c}°C · thấp {normals.min_c}°C · {normals.humidity}%RH</dd></div>
      </dl>
    </section>
  )
}

function TruthTable({ rows }: { rows: Array<[string, string, string]> }) {
  return (
    <table className="data-table env-truth">
      <thead><tr><th scope="col">Đại lượng</th><th scope="col">Thật (môi trường)</th><th scope="col">Cảm biến báo</th></tr></thead>
      <tbody>
        {rows.map(([label, truth, sensor]) => (
          <tr key={label}>
            <td>{label}</td>
            <td data-label="Thật">{truth}</td>
            <td data-label="Cảm biến">{sensor}</td>
          </tr>
        ))}
      </tbody>
    </table>
  )
}

type Reading = (capabilityId: string, propertyId: string) => unknown

function KitchenCard({ environment, reading }: { environment: EnvironmentSnapshot; reading: Reading }) {
  const kitchen = environment.kitchen
  const firmware = environment.firmware
  if (!kitchen) return null
  const offsets = kitchen.sensor_offsets
  const flags = firmware ? [
    firmware.gasBand === 2 ? 'gas ở dải báo động' : firmware.gasBand === 1 ? 'gas ở dải cảnh báo' : null,
    firmware.heatHigh ? 'nhiệt ≥ 43°C' : null,
    firmware.heatRise ? 'nhiệt tăng ≥ 8°C/60 s' : null,
    firmware.humiditySustained ? 'ẩm ≥ 90% đủ 10 phút' : null,
    firmware.dhtHealthy ? null : 'DHT11 lỗi',
    firmware.mq2State !== 'ready' ? `MQ-2 ${firmware.mq2State}` : null,
  ].filter(Boolean) : []
  return (
    <section className="env-card">
      <h4>Bếp</h4>
      <p className="env-card__lead">
        Thông gió {kitchen.ventilation_ach} lần/giờ · {kitchen.cooking ? 'đang nấu ăn' : 'không nấu'} · sai số riêng của DHT11
        {' '}{offsets.temperature_c >= 0 ? '+' : ''}{offsets.temperature_c}°C, {offsets.humidity >= 0 ? '+' : ''}{offsets.humidity}%RH
      </p>
      <TruthTable rows={[
        ['Nhiệt độ', `${kitchen.temperature_c}°C`, show(reading('temperature_measurement', 'temperature'), '°C')],
        ['Độ ẩm', `${kitchen.humidity}%RH`, show(reading('humidity_measurement', 'humidity'), '%RH')],
        ['Khí gas', `${kitchen.gas_percent_lel}% LEL (${kitchen.gas_ppm} ppm)`, show(reading('gas_measurement', 'gas_level'), '% LEL')],
        ['Lửa', yes(kitchen.flame), reading('flame_detection', 'flame_detected') === true ? 'Có' : 'Không'],
      ]} />
      <p className="field-help">Firmware đang thấy: {flags.length ? flags.join(' · ') : 'mọi chỉ số trong ngưỡng'}.</p>
    </section>
  )
}

function GardenCard({ environment, reading }: { environment: EnvironmentSnapshot; reading: Reading }) {
  const garden = environment.garden
  if (!garden) return null
  return (
    <section className="env-card">
      <h4>Vườn và bể nước</h4>
      <p className="env-card__lead">Đất thịt, tầng rễ 0,3 m · ET0 hôm nay {garden.et0_mm_day} mm/ngày (Hargreaves, FAO-56)</p>
      <TruthTable rows={[
        ['Độ ẩm đất', `${garden.soil_percent}% (θ = ${garden.soil_theta}, đã cạn ${garden.depletion_percent}% nước hữu hiệu)`, show(reading('soil_moisture_measurement', 'moisture_level'), '%')],
        ['Bể nước', `${garden.tank_litres} L (${garden.tank_percent}%)`, `${show(reading('water_level_measurement', 'level_normalized'), '%')} · ${show(reading('water_level_measurement', 'water_availability'))}`],
      ]} />
    </section>
  )
}

function RoofCard({ environment, reading }: { environment: EnvironmentSnapshot; reading: Reading }) {
  const roof = environment.roof
  if (!roof) return null
  return (
    <section className="env-card">
      <h4>Cảm biến mưa</h4>
      <p className="env-card__lead">Ướt 10 s thì báo mưa; khô 10 phút thì báo hết mưa.</p>
      <TruthTable rows={[
        ['Tấm cảm biến', roof.plate_wet ? 'Ướt' : 'Khô', reading('rain_detection', 'rain_detected') === true ? 'Đang mưa' : 'Không mưa'],
        ['Mái', '—', show(reading('cover_controller', 'movement'))],
      ]} />
    </section>
  )
}

type Apply = (key: string, action: EnvironmentAction) => Promise<void>
const intervene = (changes: Record<string, unknown>): EnvironmentAction => ({ type: 'intervene', changes })

function Choice<T extends string | number | boolean | null>({
  label,
  options,
  value,
  onChoose,
  disabled,
}: {
  label: string
  options: Array<{ value: T; label: string }>
  value: T
  onChoose: (value: T) => void
  disabled: boolean
}) {
  return (
    <div className="env-control">
      <span>{label}</span>
      <div aria-label={label} className="segmented" role="group">
        {options.map((option) => (
          <button aria-pressed={option.value === value} disabled={disabled} key={String(option.value)} onClick={() => onChoose(option.value)} type="button">
            {option.label}
          </button>
        ))}
      </div>
    </div>
  )
}

function RampControl({
  label,
  unit,
  min,
  max,
  current,
  held,
  defaultRate,
  onHold,
  onRelease,
  disabled,
}: {
  label: string
  unit: string
  min: number
  max: number
  current: number
  held?: { target: number; ratePerMin: number }
  defaultRate: number
  onHold: (target: number, rate: number) => void
  onRelease: () => void
  disabled: boolean
}) {
  const [target, setTarget] = useState(String(held?.target ?? Math.round(current + 5)))
  const [rate, setRate] = useState(String(held?.ratePerMin ?? defaultRate))
  const valid = Number.isFinite(Number(target)) && Number(target) >= min && Number(target) <= max && Number(rate) > 0 && Number(rate) <= 60
  return (
    <div className="env-control">
      <span>{label} {held ? <small>· đang giữ {held.target}{unit}</small> : <small>· tự nhiên</small>}</span>
      <div className="env-control__inputs">
        <label><small>Tới</small><input disabled={disabled} max={max} min={min} onChange={(event) => setTarget(event.target.value)} type="number" value={target} /></label>
        <label><small>{unit}/phút</small><input disabled={disabled} max={60} min={0.1} onChange={(event) => setRate(event.target.value)} step={0.5} type="number" value={rate} /></label>
        <button className="button button--quiet button--compact" disabled={disabled || !valid} onClick={() => onHold(Number(target), Number(rate))} type="button">Giữ</button>
        <button className="button button--quiet button--compact" disabled={disabled || !held} onClick={onRelease} type="button">Thả về tự nhiên</button>
      </div>
    </div>
  )
}

function HazardActions({ apply, busy, environment }: { apply: Apply; busy: string; environment: EnvironmentSnapshot }) {
  const i = environment.interventions
  const disabled = Boolean(busy)
  return (
    <div className="env-actions__grid">
      <Choice
        disabled={disabled}
        label="Rò rỉ gas"
        onChoose={(value) => void apply('gas', intervene({ gas_leak_l_min: value }))}
        options={[
          { value: null, label: 'Không' },
          { value: 1.5, label: '1,5 L/phút (quên khóa bếp)' },
          { value: 11.4, label: '11 L/phút (tuột ống)' },
        ]}
        value={i.gasLeakLitresPerMinute ? (i.gasLeakLitresPerMinute < 5 ? 1.5 : 11.4) : null}
      />
      <Choice
        disabled={disabled}
        label="Thông gió"
        onChoose={(value) => void apply('vent', intervene({ ventilation: value }))}
        options={[{ value: 'closed', label: 'Đóng kín (0,5/giờ)' }, { value: 'exhaust', label: 'Quạt hút (5/giờ)' }]}
        value={i.ventilation ?? 'closed'}
      />
      <Choice
        disabled={disabled}
        label="Ngọn lửa"
        onChoose={(value) => void apply('flame', intervene({ flame: value }))}
        options={[{ value: false, label: 'Không' }, { value: true, label: 'Có lửa' }]}
        value={i.flame === true}
      />
      <Choice
        disabled={disabled}
        label="Hỏng cảm biến"
        onChoose={(value) => void apply('fault', intervene({ dht_fault: value === 'dht', mq2_fault: value === 'mq2' }))}
        options={[{ value: 'none', label: 'Không' }, { value: 'dht', label: 'DHT11' }, { value: 'mq2', label: 'MQ-2' }]}
        value={i.dhtFault ? 'dht' : i.mq2Fault ? 'mq2' : 'none'}
      />
      <RampControl
        current={environment.kitchen?.temperature_c ?? 26}
        defaultRate={2}
        disabled={disabled}
        held={i.kitchenTemperature}
        label="Nhiệt độ không khí bếp"
        max={90}
        min={0}
        onHold={(target, rate) => void apply('temp', intervene({ kitchen_temperature: { target, rate_per_min: rate } }))}
        onRelease={() => void apply('temp', intervene({ kitchen_temperature: null }))}
        unit="°C"
      />
      <RampControl
        current={environment.kitchen?.humidity ?? 70}
        defaultRate={3}
        disabled={disabled}
        held={i.kitchenHumidity}
        label="Độ ẩm không khí bếp"
        max={100}
        min={0}
        onHold={(target, rate) => void apply('hum', intervene({ kitchen_humidity: { target, rate_per_min: rate } }))}
        onRelease={() => void apply('hum', intervene({ kitchen_humidity: null }))}
        unit="%"
      />
    </div>
  )
}

function NumberSet({ label, help, min, max, onSet, disabled }: {
  label: string
  help: string
  min: number
  max: number
  onSet: (value: number) => void
  disabled: boolean
}) {
  const [value, setValue] = useState('')
  const valid = value !== '' && Number(value) >= min && Number(value) <= max
  return (
    <div className="env-control">
      <span>{label} <small>· {help}</small></span>
      <div className="env-control__inputs">
        <input disabled={disabled} max={max} min={min} onChange={(event) => setValue(event.target.value)} placeholder={`${min}–${max}`} type="number" value={value} />
        <button className="button button--quiet button--compact" disabled={disabled || !valid} onClick={() => onSet(Number(value))} type="button">Đặt</button>
      </div>
    </div>
  )
}

function GardenRoofActions({ apply, busy, environment, kind }: { apply: Apply; busy: string; environment: EnvironmentSnapshot; kind: 'irrigation' | 'roof' }) {
  const i = environment.interventions
  const disabled = Boolean(busy)
  return (
    <div className="env-actions__grid">
      <Choice
        disabled={disabled}
        label="Mưa"
        onChoose={(value) => void apply('rain', intervene({ rain: value === 'gateway' ? null : value === 'rain' }))}
        options={[{ value: 'gateway', label: 'Theo thời tiết Gateway' }, { value: 'rain', label: 'Mưa 3 mm/giờ' }, { value: 'dry', label: 'Khô' }]}
        value={i.rain === undefined ? 'gateway' : i.rain ? 'rain' : 'dry'}
      />
      {kind === 'irrigation' && (
        <>
          <NumberSet disabled={disabled} help="điều kiện đầu cho thử nghiệm" label="Độ ẩm đất (%)" max={100} min={0} onSet={(percent) => void apply('soil', { type: 'soil', percent })} />
          <NumberSet disabled={disabled} help="châm nước hoặc xả bớt" label="Mực nước bể (%)" max={100} min={0} onSet={(percent) => void apply('tank', { type: 'tank', percent })} />
          <Choice
            disabled={disabled}
            label="Hỏng cảm biến"
            onChoose={(value) => void apply('fault', intervene({ soil_sensor_fault: value === 'soil', tank_sensor_fault: value === 'tank' }))}
            options={[{ value: 'none', label: 'Không' }, { value: 'soil', label: 'Đầu dò đất' }, { value: 'tank', label: 'Cảm biến bể' }]}
            value={i.soilSensorFault ? 'soil' : i.tankSensorFault ? 'tank' : 'none'}
          />
        </>
      )}
    </div>
  )
}

function WifiAction({ apply, busy, environment }: { apply: Apply; busy: string; environment: EnvironmentSnapshot }) {
  const [value, setValue] = useState(String(environment.interventions.wifiRssi ?? -80))
  const held = environment.interventions.wifiRssi
  const valid = Number.isInteger(Number(value)) && Number(value) >= -100 && Number(value) <= -20
  return (
    <div className="env-control env-control--wide">
      <span>
        Wi-Fi <small>· mức của vị trí {environment.wifi.mean_dbm} dBm (ITU-R P.1238), đang báo {String(environment.wifi.reported_dbm ?? '—')} dBm{held !== undefined ? `, đang giữ ${held} dBm` : ''}</small>
      </span>
      <div className="env-control__inputs">
        <input disabled={Boolean(busy)} max={-20} min={-100} onChange={(event) => setValue(event.target.value)} type="number" value={value} />
        <button className="button button--quiet button--compact" disabled={Boolean(busy) || !valid} onClick={() => void apply('wifi', intervene({ wifi_rssi: Number(value) }))} type="button">Giữ mức này</button>
        <button className="button button--quiet button--compact" disabled={Boolean(busy) || held === undefined} onClick={() => void apply('wifi', intervene({ wifi_rssi: null }))} type="button">Thả về tự nhiên</button>
      </div>
    </div>
  )
}

const STATUS_LABEL: Record<ScenarioStatus['status'], string> = {
  running: 'Đang chạy',
  passed: 'Đạt',
  failed: 'Không đạt',
  stopped: 'Đã dừng',
}

const CHECK_MARK: Record<ScenarioStatus['checks'][number]['status'], string> = {
  pending: 'status-mark',
  passed: 'status-mark status-mark--ok',
  failed: 'status-mark status-mark--error',
}

function ScenarioResult({ scenario, busy, onStop, onRestart }: {
  scenario: ScenarioStatus
  busy: string
  onStop: () => void
  onRestart: () => void
}) {
  const running = scenario.status === 'running'
  const progress = Math.min(100, (scenario.elapsed_seconds / Math.max(1, scenario.duration_seconds)) * 100)
  const passed = scenario.checks.filter((check) => check.status === 'passed').length
  return (
    <section aria-labelledby="scenario-result-title" className={`scenario-result scenario-result--${scenario.status}`}>
      <header>
        <div>
          <p>Kịch bản · {STATUS_LABEL[scenario.status]} · {passed}/{scenario.checks.length} kiểm tra đạt</p>
          <h4 id="scenario-result-title">{scenario.title}</h4>
        </div>
        <div className="run-row__actions">
          {running
            ? <button className="button button--danger button--compact" disabled={Boolean(busy)} onClick={onStop} type="button">Dừng</button>
            : <button className="button button--quiet button--compact" disabled={Boolean(busy)} onClick={onRestart} type="button">Chạy lại</button>}
        </div>
      </header>
      <div aria-label="Tiến độ" aria-valuemax={100} aria-valuemin={0} aria-valuenow={Math.round(progress)} className="scenario-result__progress" role="progressbar">
        <span style={{ width: `${progress}%` }} />
      </div>
      <p className="field-help">{clock(scenario.elapsed_seconds)} / {clock(scenario.duration_seconds)} · {scenario.summary}</p>

      <ul className="scenario-result__checks">
        {scenario.checks.map((check) => (
          <li key={check.id}>
            <i aria-hidden="true" className={CHECK_MARK[check.status]} />
            <span>{check.label}</span>
            <small>
              {check.status === 'passed' && !check.invariant && check.at_seconds !== null && `lúc ${clock(check.at_seconds)}`}
              {check.status === 'passed' && check.invariant && 'giữ đúng suốt thời gian'}
              {check.status === 'failed' && `${check.note ?? 'không đạt'}${check.at_seconds !== null ? ` (${clock(check.at_seconds)})` : ''}`}
              {check.status === 'pending' && (check.note ?? 'đang chờ')}
              {check.expected_seconds !== null && ` · dự kiến ${clock(check.expected_seconds)}`}
            </small>
          </li>
        ))}
      </ul>

      {scenario.chart.length > 0 && (
        <div className="scenario-result__charts">
          {scenario.chart.map((series) => <ScenarioChart key={series.key} series={series} status={scenario} />)}
        </div>
      )}

      <div className="scenario-result__columns">
        <section>
          <h5>Các bước</h5>
          <ol>
            {scenario.steps.map((step) => (
              <li key={`${step.at_seconds}${step.label}`}>
                <code>{clock(step.at_seconds)}</code> {step.label}
                {step.error ? <small className="scenario-result__error"> · {step.error}</small> : step.done ? <small> · xong</small> : null}
              </li>
            ))}
          </ol>
        </section>
        <section>
          <h5>Sự kiện firmware đã gửi</h5>
          {scenario.events.length === 0 ? <p className="field-help">Chưa có.</p> : (
            <ol>
              {scenario.events.map((event) => (
                <li key={`${event.at_seconds}${event.event_name}`}>
                  <code>{clock(event.at_seconds)}</code> {event.event_name}
                  {Object.keys(event.data).length > 0 && <small> · {Object.entries(event.data).map(([key, value]) => `${key}: ${String(value)}`).join(', ')}</small>}
                </li>
              ))}
            </ol>
          )}
        </section>
      </div>

      {scenario.system && (
        <p className={`notice ${scenario.system.events_found === scenario.system.events_expected ? 'notice--success' : 'notice--warning'}`}>
          Hệ thống đã ghi nhận {scenario.system.events_found}/{scenario.system.events_expected} sự kiện của kịch bản
          {scenario.system.latency_ms.median !== null && ` · độ trễ thiết bị → API trung vị ${scenario.system.latency_ms.median} ms, lớn nhất ${scenario.system.latency_ms.max} ms`}
          {scenario.system.error && ` · ${scenario.system.error}`}
        </p>
      )}

      <details>
        <summary>Cơ sở của số liệu</summary>
        <ul className="scenario-card__basis">{scenario.basis.map((line) => <li key={line}>{line}</li>)}</ul>
      </details>
    </section>
  )
}
