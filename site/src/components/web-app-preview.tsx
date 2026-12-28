"use client";

import { useEffect, useRef, useState, type CSSProperties } from "react";
import Link from "next/link";
import { ArrowUpRight, Activity, Code2, Database, Footprints, Globe2, Heart, LayoutDashboard, LockKeyhole, Moon, Smartphone } from "lucide-react";
import type { LocaleText } from "@/lib/locales/en";
import { Lines } from "@/components/marked-text";
import styles from "./web-app-preview.module.css";

const sleepValue = (hours: number) => `${Math.floor(hours)}h ${Math.round((hours % 1) * 60)}m`;

export function WebAppPreview({ text, language }: { text: LocaleText["preview"]; language: string }) {
  const days = text.days;
  const metrics = [
    { label: text.steps, icon: Footprints, unit: text.stepsUnit, title: text.stepsTitle, color: "#8bc9ff", values: [5230, 7100, 6420, 9100, 7840, 10600, 8246], value: (8246).toLocaleString(language, { useGrouping: "always" }), format: (value: number) => value.toLocaleString(language, { useGrouping: "always" }) },
    { label: text.sleep, icon: Moon, unit: "", title: text.sleepTitle, color: "#bbaaf0", values: [7.2, 6.8, 7.5, 8.1, 7.1, 8.4, 7.7], value: sleepValue(7.7), format: sleepValue },
    { label: text.heartRate, icon: Heart, unit: text.bpm, title: text.heartRateTitle, color: "#e5a1ad", values: [59, 56, 58, 55, 57, 53, 54], value: "54", format: (value: number) => `${value} ${text.bpm}` },
  ];
  const samples = [
    { label: text.restingHeartRate, identifier: "HKQuantityTypeIdentifierRestingHeartRate", unit: "count/min", value: 54 },
    { label: text.variability, identifier: "HKQuantityTypeIdentifierHeartRateVariabilitySDNN", unit: "ms", value: 48 },
  ];
  const [view, setView] = useState("dashboard");
  const [metric, setMetric] = useState(0);
  const [sampleIndex, setSampleIndex] = useState(0);
  const [arrived, setArrived] = useState(false);
  const ref = useRef<HTMLElement>(null);
  useEffect(() => {
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) { setArrived(true); observer.disconnect(); }
    }, { threshold: 0.15 });
    if (ref.current) observer.observe(ref.current);
    return () => observer.disconnect();
  }, []);
  const selected = metrics[metric];
  const sample = samples[sampleIndex];
  const response = JSON.stringify({ metrics: [{ identifier: sample.identifier, unit: sample.unit, value: sample.value, timestamp: 1792713600000 }] }, null, 2);

  return <figure ref={ref} className={styles.scene} data-arrived={arrived}>
    <div className={styles.connection} aria-label={text.connectionLabel}>
      <span><Smartphone aria-hidden />{text.iphone}</span>
      <i className={styles.connectionLine} aria-hidden />
      <span><Database aria-hidden />{text.database}</span>
      <i className={styles.connectionLine} aria-hidden />
      <span><Globe2 aria-hidden />{text.web}</span>
    </div>
    <div className={styles.preview}>
      <div className={styles.browserBar}>
        <div className={styles.windowDots} aria-hidden><i /><i /><i /></div>
        <span className={styles.address}><LockKeyhole size={12} aria-hidden />app.pulshealth.com</span>
      </div>
      <div className={styles.toolbar}>
        <div className={styles.controls} role="group" aria-label={text.label}>
          <button type="button" aria-pressed={view === "dashboard"} aria-controls="web-app-preview-content" onClick={() => setView("dashboard")}><LayoutDashboard size={16} aria-hidden />{text.dashboard}</button>
          <button type="button" aria-pressed={view === "api"} aria-controls="web-app-preview-content" onClick={() => setView("api")}><Code2 size={16} aria-hidden />API</button>
        </div>
        <Link className={styles.openLink} href={view === "dashboard" ? "https://app.pulshealth.com/demo" : "/docs/api-reference/"}>{view === "dashboard" ? text.openDashboard : text.apiReference}<ArrowUpRight size={15} aria-hidden /></Link>
      </div>
      <div id="web-app-preview-content">
        {view === "dashboard" ? <div className={styles.dashboard}>
          <div className={styles.dashboardHeading}><div><h3>{text.heading}</h3></div><span className={styles.syncStatus}><i aria-hidden />{text.synced}</span></div>
          <div className={styles.metrics} role="group" aria-label={text.metricsLabel}>
            {metrics.map((item, index) => <button type="button" key={item.label} aria-pressed={metric === index} aria-controls="health-week-chart" onClick={() => setMetric(index)} style={{ "--metric-color": item.color } as CSSProperties}>
              <span className={styles.metricLabel}><item.icon size={15} aria-hidden />{item.label}</span>
              <strong>{item.value}{index !== 1 && <small>{item.unit}</small>}</strong>
              <span className={styles.metricUnderline} aria-hidden />
            </button>)}
          </div>
          <div id="health-week-chart" className={styles.chart} style={{ "--metric-color": selected.color } as CSSProperties}>
            <div className={styles.chartHeading}><h4>{selected.title}</h4><span>{text.lastDays}</span></div>
            <div key={metric} className={styles.bars} role="img" aria-label={`${selected.title}. ${days.map((day, index) => `${day}: ${selected.format(selected.values[index])}`).join(", ")}`}>
              {selected.values.map((value, index) => <div className={styles.barColumn} key={days[index]}>
                <div className={styles.barTrack}><span className={styles.barValue}>{selected.format(value)}</span><i style={{ height: `${value / Math.max(...selected.values) * 85}%`, animationDelay: `${index * 65}ms` }} /></div>
                <span className={styles.day}>{days[index]}</span>
              </div>)}
            </div>
          </div>
          <div className={styles.workout}><span className={styles.workoutIcon}><Activity size={20} aria-hidden /></span><div><strong>{text.workout}</strong><span>{text.latestWorkout}</span></div><p>{(5.2).toLocaleString(language)} <small>km</small></p><p>31 <small>{text.min}</small></p></div>
        </div> : <div className={styles.apiPanel}>
          <div className={styles.apiIntro}><Code2 size={28} strokeWidth={1.3} aria-hidden /><h3><Lines text={text.apiHeading} /></h3><p>{text.apiText}</p><Link href="/docs/api/">{text.apiLink} <ArrowUpRight size={15} aria-hidden /></Link></div>
          <div className={styles.codePanel}>
            <div className={styles.sampleControls}><label htmlFor="sample-metric">{text.request}</label><select id="sample-metric" value={sampleIndex} onChange={e => setSampleIndex(Number(e.target.value))}>{samples.map((s, i) => <option key={s.identifier} value={i}>{s.label}</option>)}</select></div>
            <div className={styles.request}><span>GET</span><code>/v1/metrics/latest?types={sample.identifier}</code></div>
            <div className={styles.responseLabel}><span>200 OK</span>{text.response}</div>
            <pre key={sample.identifier} tabIndex={0} aria-label={`${text.response}: ${sample.label}`}><code>{response}</code></pre>
          </div>
        </div>}
      </div>
    </div>
    {view === "api" && <figcaption className={styles.caption}>{text.apiNote}</figcaption>}
  </figure>;
}
