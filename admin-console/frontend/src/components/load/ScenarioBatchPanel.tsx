import { useCallback, useEffect, useMemo, useState } from 'react'
import { fetchScenarioBatch, fetchScenarios, startScenarioBatch, stopScenarioBatch } from '../../api'
import type { ScenarioBatchSummary, ScenarioDescription, SimulationRun } from '../../types'
import { clock } from '../device/scenario-format'
import { formatNumber, readError } from '../format'

const PRODUCT_LABEL: Record<ScenarioDescription['product'], string> = {
  hazard: 'An toàn bếp',
  irrigation: 'Tưới cây',
  roof: 'Mái che',
  any: 'Mọi thiết bị',
}

/**
 * "Kịch bản hàng loạt": one device scenario on many running devices of a run,
 * started one after another over a spread, so the whole system meets for
 * example 200 gas alarms in a minute. Each device grades its own checks;
 * this panel counts them and reads back how many events the backend kept.
 */
export function ScenarioBatchPanel({ runs }: { runs: SimulationRun[] }) {
  const candidates = useMemo(() => runs.filter((run) => ['running', 'completed', 'partial'].includes(run.status)), [runs])
  const [runId, setRunId] = useState('')
  const [catalog, setCatalog] = useState<ScenarioDescription[]>([])
  const [scenarioId, setScenarioId] = useState('gas_hose_detached')
  const [count, setCount] = useState(50)
  const [spread, setSpread] = useState(60)
  const [batch, setBatch] = useState<ScenarioBatchSummary | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const selectedRun = runId || candidates[0]?.id || ''

  useEffect(() => {
    void fetchScenarios().then(setCatalog).catch(() => undefined)
  }, [])

  const load = useCallback(async () => {
    if (!selectedRun) return
    try {
      setBatch(await fetchScenarioBatch(selectedRun))
    } catch {
      // A transient poll failure keeps the last summary.
    }
  }, [selectedRun])

  useEffect(() => {
    void load()
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') void load()
    }, 3000)
    return () => window.clearInterval(timer)
  }, [load])

  const start = async () => {
    setBusy(true)
    try {
      setBatch(await startScenarioBatch(selectedRun, { scenario_id: scenarioId, count, spread_seconds: spread }))
      setError('')
    } catch (caught) {
      setError(readError(caught, 'Không bắt đầu được kịch bản hàng loạt.'))
    } finally {
      setBusy(false)
    }
  }

  const stop = async () => {
    setBusy(true)
    try {
      await stopScenarioBatch(selectedRun)
      await load()
    } catch (caught) {
      setError(readError(caught, 'Không dừng được.'))
    } finally {
      setBusy(false)
    }
  }

  const live = batch && !batch.stopped && (batch.counts.waiting + batch.counts.running) > 0
  const scenario = catalog.find((item) => item.id === scenarioId)

  return (
    <section aria-labelledby="batch-title" className="scenario-batch">
      <header className="work-panel__heading">
        <div>
          <h3 id="batch-title">Kịch bản hàng loạt</h3>
          <p>
            Chạy cùng một kịch bản thiết bị trên nhiều thiết bị đang chạy của một run (rải đều trong khoảng thời gian chọn),
            để xem cả hệ thống phản ứng với nhiều sự cố cùng lúc. Mỗi thiết bị tự chấm các kiểm tra của mình.
          </p>
        </div>
      </header>
      {error && <p className="notice notice--error" role="alert">{error}</p>}
      {candidates.length === 0 ? <p className="field-help">Chưa có run nào đang chạy thiết bị.</p> : (
        <>
          <div className="scenario-batch__grid">
            <label className="field">
              <span>Run</span>
              <select disabled={Boolean(live)} onChange={(event) => setRunId(event.target.value)} value={selectedRun}>
                {candidates.map((run) => (
                  <option key={run.id} value={run.id}>
                    {run.config.email_prefix} · {formatNumber(run.progress.devices_claimed)} thiết bị
                  </option>
                ))}
              </select>
            </label>
            <label className="field">
              <span>Kịch bản</span>
              <select disabled={Boolean(live)} onChange={(event) => setScenarioId(event.target.value)} value={scenarioId}>
                {catalog.map((item) => <option key={item.id} value={item.id}>{PRODUCT_LABEL[item.product]} · {item.title}</option>)}
              </select>
              {scenario && <small>Dài {clock(scenario.duration_seconds)} mỗi thiết bị.</small>}
            </label>
            <label className="field">
              <span>Số thiết bị</span>
              <input disabled={Boolean(live)} max={2000} min={1} onChange={(event) => setCount(Number(event.target.value))} type="number" value={count} />
              <small>Lấy theo thứ tự MAC trong các thiết bị hợp kịch bản.</small>
            </label>
            <label className="field">
              <span>Rải trong (giây)</span>
              <input disabled={Boolean(live)} max={3600} min={0} onChange={(event) => setSpread(Number(event.target.value))} type="number" value={spread} />
              <small>0 = tất cả cùng lúc.</small>
            </label>
          </div>
          <div className="run-row__actions">
            {live
              ? <button className="button button--danger" disabled={busy} onClick={() => void stop()} type="button">Dừng kịch bản hàng loạt</button>
              : <button className="button button--primary" disabled={busy || !selectedRun || count < 1} onClick={() => void start()} type="button">Bắt đầu</button>}
          </div>
        </>
      )}

      {batch && (
        <article className="probe-card">
          <header>
            <strong>{batch.title} · {formatNumber(batch.devices)} thiết bị{batch.stopped ? ' · đã dừng' : ''}</strong>
            <small>
              Chờ {batch.counts.waiting} · đang chạy {batch.counts.running} · đạt {batch.counts.passed} · không đạt {batch.counts.failed}
              {batch.counts.stopped > 0 && ` · dừng ${batch.counts.stopped}`}{batch.counts.error > 0 && ` · lỗi khởi động ${batch.counts.error}`}
            </small>
          </header>
          <table className="data-table">
            <thead>
              <tr><th scope="col">Kiểm tra</th><th scope="col">Dự kiến</th><th scope="col">Đạt</th><th scope="col">Không đạt</th><th scope="col">Trung vị</th><th scope="col">Chậm nhất</th></tr>
            </thead>
            <tbody>
              {batch.checks.map((check) => (
                <tr key={check.id}>
                  <td>{check.label}</td>
                  <td data-label="Dự kiến">{check.expected_seconds === null ? '—' : clock(check.expected_seconds)}</td>
                  <td data-label="Đạt">{check.passed}</td>
                  <td data-label="Không đạt">{check.failed}</td>
                  <td data-label="Trung vị">{check.median_seconds === null ? '—' : clock(check.median_seconds)}</td>
                  <td data-label="Chậm nhất">{check.max_seconds === null ? '—' : clock(check.max_seconds)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          {batch.system.events_expected > 0 && (
            <p className="field-help">
              Backend đã ghi {formatNumber(batch.system.events_found)}/{formatNumber(batch.system.events_expected)} sự kiện
              {batch.system.median_latency_ms !== null && ` · độ trễ trung vị ${formatNumber(batch.system.median_latency_ms)} ms`}
              {' '}(kiểm 10 s sau khi mỗi thiết bị xong).
            </p>
          )}
          {batch.failures.length > 0 && (
            <details>
              <summary>Thiết bị không đạt ({batch.failures.length} đầu tiên)</summary>
              <ul className="scenario-card__basis">
                {batch.failures.map((failure) => <li key={`${failure.mac}${failure.check}`}><code>{failure.mac}</code> · {failure.check}{failure.note ? ` · ${failure.note}` : ''}</li>)}
              </ul>
            </details>
          )}
        </article>
      )}
    </section>
  )
}
