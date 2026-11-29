import { useEffect, useMemo, useRef, useState } from 'react'
import type { ScenarioChartSeries, ScenarioStatus } from '../../types'
import { clock } from './scenario-format'

const HEIGHT = 220
const LEFT = 44
const RIGHT = 12
const TOP = 12
const BOTTOM = 26

const niceStep = (span: number): number => {
  const raw = span / 4
  const magnitude = 10 ** Math.floor(Math.log10(Math.max(raw, 1e-9)))
  for (const factor of [1, 2, 2.5, 5, 10]) if (factor * magnitude >= raw) return factor * magnitude
  return 10 * magnitude
}

/**
 * One reported value over a scenario: a single 2px line on one axis, the
 * firmware thresholds as labelled dashed lines and the scenario steps as
 * hairlines. Hover shows the value at that moment; the table holds the data.
 */
export function ScenarioChart({
  series,
  status,
}: {
  series: ScenarioChartSeries & { key: string }
  status: ScenarioStatus
}) {
  const [active, setActive] = useState<number | null>(null)
  // The plot is drawn at its real pixel width, so labels stay 11 px at any size.
  const frame = useRef<HTMLDivElement | null>(null)
  const [WIDTH, setWidth] = useState(640)
  useEffect(() => {
    const element = frame.current
    if (!element || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(([entry]) => setWidth(Math.max(280, Math.round(entry.contentRect.width))))
    observer.observe(element)
    return () => observer.disconnect()
  }, [])
  const points = useMemo(() => status.points
    .map((point) => ({ t: point.t, value: Number(point.values[series.key]) }))
    .filter((point) => Number.isFinite(point.value)), [status.points, series.key])
  const duration = Math.max(status.duration_seconds, points.at(-1)?.t ?? 0, 1)
  const thresholds = series.thresholds ?? []
  const values = [...points.map((point) => point.value), ...thresholds.map((item) => item.value)]
  const rawMin = values.length ? Math.min(...values) : 0
  const rawMax = values.length ? Math.max(...values) : 1
  const pad = Math.max(1, (rawMax - rawMin) * 0.08)
  const step = niceStep(rawMax - rawMin + 2 * pad)
  // Gas, humidity, soil and tank levels are never negative: their axis starts at 0.
  const low = rawMin >= 0 ? Math.max(0, Math.floor((rawMin - pad) / step) * step) : Math.floor((rawMin - pad) / step) * step
  const high = Math.ceil((rawMax + pad) / step) * step
  const plotWidth = WIDTH - LEFT - RIGHT
  const plotHeight = HEIGHT - TOP - BOTTOM
  const x = (t: number) => LEFT + (t / duration) * plotWidth
  const y = (value: number) => TOP + (1 - (value - low) / Math.max(high - low, 1e-9)) * plotHeight
  const ticks: number[] = []
  for (let tick = low; tick <= high + step / 2; tick += step) ticks.push(Number(tick.toFixed(6)))
  const roughStep = duration / Math.max(2, Math.floor(plotWidth / 90))
  const timeStep = [30, 60, 120, 300, 600, 900, 1800].find((candidate) => candidate >= roughStep) ?? 3600
  const timeTicks: number[] = []
  for (let t = 0; t <= duration; t += timeStep) timeTicks.push(t)
  const path = points.map((point, index) => `${index === 0 ? 'M' : 'L'}${x(point.t).toFixed(1)},${y(point.value).toFixed(1)}`).join(' ')
  const activePoint = active === null ? null : points[active]
  const last = points.at(-1)
  const readout = activePoint
    ? `${clock(activePoint.t)} · ${activePoint.value} ${series.unit}`
    : last ? `Hiện tại ${last.value} ${series.unit}` : 'Chưa có mẫu'

  const onMove = (event: React.MouseEvent<SVGRectElement>) => {
    if (points.length === 0) return
    const box = event.currentTarget.getBoundingClientRect()
    const t = ((event.clientX - box.left) / box.width) * duration
    let best = 0
    for (let index = 1; index < points.length; index += 1) {
      if (Math.abs(points[index].t - t) < Math.abs(points[best].t - t)) best = index
    }
    setActive(best)
  }

  const sampled = points.filter((_, index) => index % Math.max(1, Math.ceil(points.length / 40)) === 0)

  return (
    <figure className="scenario-chart">
      <figcaption>
        <strong>{series.label} ({series.unit})</strong>
        <span aria-live="polite">{readout}</span>
      </figcaption>
      <div className="scenario-chart__frame" ref={frame}>
      <svg aria-label={`${series.label}: ${readout}`} className="scenario-chart__plot" height={HEIGHT} role="img" viewBox={`0 0 ${WIDTH} ${HEIGHT}`} width={WIDTH}>
        {ticks.map((tick) => (
          <g key={`y${tick}`}>
            <line className="scenario-chart__grid" x1={LEFT} x2={WIDTH - RIGHT} y1={y(tick)} y2={y(tick)} />
            <text className="scenario-chart__tick" textAnchor="end" x={LEFT - 6} y={y(tick) + 4}>{tick}</text>
          </g>
        ))}
        {timeTicks.map((t) => (
          <text className="scenario-chart__tick" key={`t${t}`} textAnchor="middle" x={x(t)} y={HEIGHT - 8}>{clock(t)}</text>
        ))}
        {status.steps.filter((item) => item.at_seconds > 0).map((item) => (
          <g key={`s${item.at_seconds}${item.label}`}>
            <line className="scenario-chart__step" x1={x(item.at_seconds)} x2={x(item.at_seconds)} y1={TOP} y2={TOP + plotHeight} />
            <title>{`${clock(item.at_seconds)} · ${item.label}`}</title>
          </g>
        ))}
        {thresholds.map((item, index) => (
          <g key={`h${item.value}`}>
            <line
              className={`scenario-chart__threshold${index === thresholds.length - 1 && thresholds.length > 1 ? ' scenario-chart__threshold--high' : ''}`}
              x1={LEFT}
              x2={WIDTH - RIGHT}
              y1={y(item.value)}
              y2={y(item.value)}
            />
            <text className="scenario-chart__threshold-label" textAnchor="end" x={WIDTH - RIGHT - 4} y={y(item.value) - 4}>{item.label}</text>
          </g>
        ))}
        {path && <path className="scenario-chart__line" d={path} />}
        {last && <circle className="scenario-chart__dot" cx={x(last.t)} cy={y(last.value)} r={4} />}
        {activePoint && (
          <g>
            <line className="scenario-chart__cursor" x1={x(activePoint.t)} x2={x(activePoint.t)} y1={TOP} y2={TOP + plotHeight} />
            <circle className="scenario-chart__dot" cx={x(activePoint.t)} cy={y(activePoint.value)} r={4} />
          </g>
        )}
        <rect
          className="scenario-chart__hit"
          height={plotHeight}
          onMouseLeave={() => setActive(null)}
          onMouseMove={onMove}
          width={plotWidth}
          x={LEFT}
          y={TOP}
        />
      </svg>
      </div>
      <details className="scenario-chart__table">
        <summary>Bảng số liệu ({points.length} mẫu)</summary>
        <table className="data-table">
          <thead><tr><th scope="col">Thời điểm</th><th scope="col">{series.label} ({series.unit})</th></tr></thead>
          <tbody>
            {sampled.map((point) => <tr key={point.t}><td>{clock(point.t)}</td><td>{point.value}</td></tr>)}
          </tbody>
        </table>
      </details>
    </figure>
  )
}
