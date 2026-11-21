// Tüm sayfalarda ortak kullanılan arayüz parçaları.
// Görsel bileşenler Mantine kütüphanesinden gelir (https://mantine.dev, MIT lisanslı).
import { useCallback, useEffect, useState } from 'react';
import {
  Alert, Badge as MBadge, Card as MCard, Center, Group, Loader as MLoader, Paper,
  Progress as MProgress, Table as MTable, Text, Title,
} from '@mantine/core';
import { notifications } from '@mantine/notifications';

/** Bir GET isteğini çalıştırır; { data, error, loading, reload } döndürür. */
export function useLoad(loader, deps = []) {
  const [state, setState] = useState({ data: null, error: null, loading: true });
  const reload = useCallback(() => {
    setState((s) => ({ ...s, loading: true, error: null }));
    loader()
      .then((data) => setState({ data, error: null, loading: false }))
      .catch((error) => setState({ data: null, error, loading: false }));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  useEffect(reload, [reload]);
  return { ...state, reload };
}

/** Yükleniyor / hata / içerik sarmalayıcısı. */
export function Loader({ state, children }) {
  if (state.loading && !state.data) return <Center p="lg"><MLoader size="sm" /></Center>;
  if (state.error) return <Alert color="red" variant="light">{state.error.message}</Alert>;
  return children(state.data);
}

export function Card({ title, actions, children }) {
  return (
    <MCard withBorder radius="md" padding="lg" mb="md">
      {(title || actions) && (
        <Group justify="space-between" mb="sm" wrap="wrap">
          {title && <Title order={5} style={{ display: 'flex', alignItems: 'center', gap: 8 }}>{title}</Title>}
          {actions && <Group gap="xs">{actions}</Group>}
        </Group>
      )}
      {children}
    </MCard>
  );
}

export function Stat({ label, value, hint, icon }) {
  return (
    <Paper withBorder radius="md" p="md">
      <Group justify="space-between" align="flex-start" wrap="nowrap">
        <div>
          <Text size="xs" c="dimmed" tt="uppercase" fw={600}>{label}</Text>
          <Text fz={26} fw={700} mt={4}>{value}</Text>
          {hint && <Text size="xs" c="dimmed" mt={2}>{hint}</Text>}
        </div>
        {icon}
      </Group>
    </Paper>
  );
}

/** Basit tablo: columns = [{ key, label, render?, align? }] */
export function Table({ columns, rows, empty = 'Kayıt yok.', rowKey }) {
  if (!rows || rows.length === 0) return <Text c="dimmed" size="sm">{empty}</Text>;
  return (
    <MTable.ScrollContainer minWidth={500}>
      <MTable striped highlightOnHover verticalSpacing="xs">
        <MTable.Thead>
          <MTable.Tr>
            {columns.map((c) => <MTable.Th key={c.key} ta={c.align === 'right' ? 'right' : 'left'}>{c.label}</MTable.Th>)}
          </MTable.Tr>
        </MTable.Thead>
        <MTable.Tbody>
          {rows.map((r, i) => (
            <MTable.Tr key={rowKey ? rowKey(r) : i}>
              {columns.map((c) => (
                <MTable.Td key={c.key} ta={c.align === 'right' ? 'right' : 'left'}
                  style={c.align === 'right' ? { fontVariantNumeric: 'tabular-nums' } : undefined}>
                  {c.render ? c.render(r) : r[c.key] ?? '—'}
                </MTable.Td>
              ))}
            </MTable.Tr>
          ))}
        </MTable.Tbody>
      </MTable>
    </MTable.ScrollContainer>
  );
}

/** İşlem sonuçları sağ altta bildirim olarak gösterilir; bu bileşen geriye dönük uyumluluk için durur. */
export function Notice() {
  return null;
}

/** Bir işlemi çalıştırıp sonucu bildirim olarak gösterir. */
export function useAction() {
  const run = async (fn, after) => {
    try {
      const res = await fn();
      notifications.show({ color: 'teal', message: res?.message || 'İşlem tamamlandı.' });
      if (after) after(res);
      return true;
    } catch (e) {
      notifications.show({ color: 'red', title: 'İşlem yapılamadı', message: e.message, autoClose: 7000 });
      return false;
    }
  };
  return { notice: null, setNotice: () => {}, run };
}

// ---- Biçimlendirme -------------------------------------------------------

export const STATUS_LABELS = {
  not_started: 'Başlanmadı',
  in_progress: 'Çalışılıyor',
  learned: 'Öğrenildi',
  review_needed: 'Tekrar gerekli',
  open: 'Açık',
  completed: 'Tamamlandı',
  draft: 'Taslak',
  published: 'Yayımlandı',
  active: 'Aktif',
  inactive: 'Pasif',
  planned: 'Planlandı',
  closed: 'Kapandı',
  student: 'Öğrenci',
  coach: 'Koç',
  admin: 'Admin',
  plan_completion: 'Plan maddesi',
};

const BADGE_COLORS = {
  in_progress: 'yellow', draft: 'yellow', planned: 'yellow',
  learned: 'teal', completed: 'teal', published: 'teal', active: 'teal',
  review_needed: 'red', inactive: 'red', closed: 'gray',
  coach: 'blue', admin: 'violet', student: 'gray',
};

export function Badge({ value }) {
  return <MBadge variant="light" color={BADGE_COLORS[value] || 'gray'} radius="sm">{STATUS_LABELS[value] || value}</MBadge>;
}

export function fmtDate(v) {
  if (!v) return '—';
  const d = new Date(v.length === 10 ? v + 'T00:00:00' : v);
  return d.toLocaleDateString('tr-TR', { day: '2-digit', month: 'short', year: 'numeric' });
}

export function fmtDateTime(v) {
  if (!v) return '—';
  return new Date(v).toLocaleString('tr-TR', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' });
}

export const fmtNum = (v, digits = 0) =>
  v === null || v === undefined ? '—' : Number(v).toLocaleString('tr-TR', { maximumFractionDigits: digits });

/** 280 -> "4 sa 40 dk" */
export function fmtDuration(min) {
  const m = Math.round(min || 0);
  if (m < 60) return m + ' dk';
  return Math.floor(m / 60) + ' sa' + (m % 60 ? ' ' + (m % 60) + ' dk' : '');
}

/** Tarihten o haftanın pazartesisini (YYYY-MM-DD) bulur. */
export function mondayOf(date = new Date()) {
  const d = new Date(date);
  const day = (d.getDay() + 6) % 7; // pazartesi = 0
  d.setDate(d.getDate() - day);
  return toIso(d);
}

export function addDays(iso, n) {
  const d = new Date(iso + 'T00:00:00');
  d.setDate(d.getDate() + n);
  return toIso(d);
}

export function toIso(d) {
  const p = (x) => String(x).padStart(2, '0');
  return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate());
}

export const DAY_SHORT = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
export const DAY_LONG = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

/** Her derse sabit bir renk (kartların sol şeridi ve başlığı için). */
const COURSE_COLORS = ['blue', 'grape', 'orange', 'teal', 'pink', 'indigo', 'cyan', 'lime'];
export function courseColor(name = '') {
  let h = 0;
  for (const ch of name) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  return COURSE_COLORS[h % COURSE_COLORS.length];
}

/** Küçük çizgi grafik (SVG). series = [{ name, points: [{x: etiket, y: sayı}] }] */
export function LineChart({ series, height = 220 }) {
  const colors = ['#228be6', '#fd7e14', '#12b886', '#e64980', '#7950f2', '#15aabf', '#82c91e', '#fa5252'];
  const labels = [...new Set(series.flatMap((s) => s.points.map((p) => p.x)))].sort();
  const ys = series.flatMap((s) => s.points.map((p) => p.y));
  if (labels.length === 0) return <Text c="dimmed" size="sm">Veri yok.</Text>;
  const maxY = Math.max(...ys, 1);
  const minY = Math.min(...ys, 0);
  const W = 640, H = height, L = 36, R = 12, T = 12, B = 28;
  const x = (label) => L + (labels.length === 1 ? 0 : (labels.indexOf(label) * (W - L - R)) / (labels.length - 1));
  const y = (v) => T + (H - T - B) * (1 - (v - minY) / (maxY - minY || 1));
  const ticks = [minY, (minY + maxY) / 2, maxY];
  return (
    <div className="chart">
      <svg viewBox={`0 0 ${W} ${H}`} role="img">
        {ticks.map((t) => (
          <g key={t}>
            <line x1={L} x2={W - R} y1={y(t)} y2={y(t)} className="grid" />
            <text x={L - 6} y={y(t) + 4} textAnchor="end" className="axis">{fmtNum(t, 1)}</text>
          </g>
        ))}
        {labels.map((l, i) => (i % Math.ceil(labels.length / 8) === 0) && (
          <text key={l} x={x(l)} y={H - 8} textAnchor="middle" className="axis">{fmtDate(l).slice(0, 6)}</text>
        ))}
        {series.map((s, si) => (
          <g key={s.name}>
            <polyline fill="none" stroke={colors[si % colors.length]} strokeWidth="2.5" strokeLinejoin="round"
              points={s.points.map((p) => `${x(p.x)},${y(p.y)}`).join(' ')} />
            {s.points.map((p) => (
              <circle key={p.x} cx={x(p.x)} cy={y(p.y)} r="3.5" fill="white" stroke={colors[si % colors.length]} strokeWidth="2">
                <title>{s.name}: {fmtNum(p.y, 2)} ({fmtDate(p.x)})</title>
              </circle>
            ))}
          </g>
        ))}
      </svg>
      <div className="legend">
        {series.map((s, si) => (
          <span key={s.name}><i style={{ background: colors[si % colors.length] }} />{s.name}</span>
        ))}
      </div>
    </div>
  );
}

/** Yüzde çubuğu */
export function Progress({ value }) {
  const v = Math.max(0, Math.min(100, value || 0));
  return <MProgress value={v} size="md" radius="xl" color={v >= 70 ? 'teal' : v >= 40 ? 'yellow' : 'red'} title={fmtNum(v, 1) + '%'} />;
}
