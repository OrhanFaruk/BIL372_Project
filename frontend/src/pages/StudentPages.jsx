// ÖĞRENCİ PANELİ — ara rapor 4.1
// Her sayfa backend'deki /api/student/... uç noktalarını çağırır (StudentController.java).
import { useState } from 'react';
import { Group, Select, Text } from '@mantine/core';
import { get, post } from '../api.js';
import WeekBoard from '../WeekBoard.jsx';
import {
  Badge, Card, LineChart, Loader, Notice, Progress, Stat, Table, fmtDate, fmtDateTime, fmtNum,
  mondayOf, useAction, useLoad, STATUS_LABELS,
} from '../ui.jsx';

// ---------------------------------------------------------------------------
// Ana Sayfa: bu haftanın planı, son denemeler, kazanım özeti
// ---------------------------------------------------------------------------
export function Home({ go }) {
  const state = useLoad(() => get('/student/home'));
  return (
    <Loader state={state}>
      {(d) => {
        const w = d.thisWeek;
        const summary = Object.fromEntries(d.outcomeSummary.map((r) => [r.status, r.count]));
        return (
          <>
            <div className="stats">
              <Stat label="Bu hafta tamamlanan madde"
                value={w ? `${w.completed_items} / ${w.planned_items}` : '—'}
                hint={w ? null : 'Bu hafta için yayımlanmış plan yok'} />
              <Stat label="Bu hafta çalışılan dakika"
                value={w ? fmtNum(w.actual_minutes) : '—'}
                hint={w ? `Hedef: ${fmtNum(w.target_minutes)} dk` : null} />
              <Stat label="Son deneme neti"
                value={d.recentExams[0] ? fmtNum(d.recentExams[0].total_net, 2) : '—'}
                hint={d.recentExams[0] ? `${d.recentExams[0].exam_type} · ${fmtDate(d.recentExams[0].taken_on)}` : null} />
              <Stat label="Öğrenilen kazanım" value={fmtNum(summary.learned || 0)}
                hint={`Tekrar gerekli: ${summary.review_needed || 0}`} />
            </div>
            {w && (
              <Card title="Bu haftanın ilerlemesi" actions={<button onClick={() => go('Planım')}>Planı aç</button>}>
                <Progress value={(100 * w.completed_items) / (w.planned_items || 1)} />
              </Card>
            )}
            <div className="grid2">
              <Card title="Son denemeler">
                <Table rows={d.recentExams} columns={[
                  { key: 'taken_on', label: 'Tarih', render: (r) => fmtDate(r.taken_on) },
                  { key: 'exam_type', label: 'Tür' },
                  { key: 'total_net', label: 'Toplam net', align: 'right', render: (r) => fmtNum(r.total_net, 2) },
                ]} />
              </Card>
              <Card title="Kazanım durumları">
                <Table rows={d.outcomeSummary} columns={[
                  { key: 'status', label: 'Durum', render: (r) => <Badge value={r.status} /> },
                  { key: 'count', label: 'Kazanım sayısı', align: 'right' },
                ]} />
              </Card>
            </div>
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Planım: haftalık plan panosu ve maddeyi tamamlama (TRANSACTION 1)
// ---------------------------------------------------------------------------
export function MyPlan() {
  const [week, setWeek] = useState(mondayOf());
  const state = useLoad(() => get('/student/plan?week=' + week), [week]);
  const { run } = useAction();

  const complete = (item, values) =>
    run(() => post(`/student/plan-items/${item.id}/complete`, values), state.reload);

  return (
    <Loader state={state}>
      {(d) => {
        const weeks = d.weeks.map((w) => ({ value: w.week_start, label: fmtDate(w.week_start) + ' haftası' }));
        if (!weeks.some((w) => w.value === week)) weeks.unshift({ value: week, label: fmtDate(week) + ' haftası' });
        const done = d.items.filter((i) => i.status === 'completed').length;
        return (
          <>
            <Group mb="md" align="flex-end" justify="space-between">
              <Group align="flex-end">
                <Select label="Hafta" data={weeks} value={week} onChange={(v) => v && setWeek(v)} allowDeselect={false} w={220} />
                {d.plan && <Text c="dimmed" size="sm" pb={8}>Koç: {d.plan.coach_name}</Text>}
              </Group>
              {d.plan && (
                <Group gap="xs" pb={4}>
                  <Text size="sm" c="dimmed">{done}/{d.items.length} görev tamamlandı</Text>
                  <div style={{ width: 160 }}><Progress value={(100 * done) / (d.items.length || 1)} /></div>
                </Group>
              )}
            </Group>
            {!d.plan
              ? <Card><Text c="dimmed">Bu hafta için yayımlanmış plan yok.</Text></Card>
              : <WeekBoard weekStart={d.plan.week_start} items={d.items} mode="student" onComplete={complete} />}
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Çalışma Geçmişi: haftalık hedef / gerçekleşen
// ---------------------------------------------------------------------------
export function History() {
  const state = useLoad(() => get('/student/history'));
  return (
    <Loader state={state}>
      {(d) => (
        <>
          <Card title="Haftalık hedef ve gerçekleşen süre (son 12 hafta)">
            <LineChart series={[
              { name: 'Hedef dakika', points: [...d.weeks].reverse().map((w) => ({ x: w.week_start, y: w.target_minutes })) },
              { name: 'Gerçekleşen dakika', points: [...d.weeks].reverse().map((w) => ({ x: w.week_start, y: w.actual_minutes })) },
            ]} />
            <Table rows={d.weeks} columns={[
              { key: 'week_start', label: 'Hafta', render: (r) => fmtDate(r.week_start) },
              { key: 'done', label: 'Tamamlanan', render: (r) => `${r.completed_items} / ${r.planned_items}` },
              { key: 'target_minutes', label: 'Hedef dk', align: 'right' },
              { key: 'actual_minutes', label: 'Gerçekleşen dk', align: 'right' },
              { key: 'actual_questions', label: 'Soru', align: 'right' },
            ]} />
          </Card>
          <Card title="Son tamamlanan maddeler">
            <Table rows={d.completedItems} columns={[
              { key: 'completed_at', label: 'Tamamlanma', render: (r) => fmtDateTime(r.completed_at) },
              { key: 'course_name', label: 'Ders' },
              { key: 'description', label: 'Kazanım', render: (r) => <><b>{r.code}</b> {r.description}</> },
              { key: 'm', label: 'Süre (gerçek / hedef)', render: (r) => `${r.actual_minutes} / ${r.target_minutes} dk` },
              { key: 'actual_questions', label: 'Soru', align: 'right' },
            ]} />
          </Card>
        </>
      )}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Kazanımlar: ders/konu bazında durum ve değişiklik geçmişi (yalnızca görüntüleme)
// ---------------------------------------------------------------------------
export function Outcomes() {
  const state = useLoad(() => get('/student/outcomes'));
  const [course, setCourse] = useState('');
  const [status, setStatus] = useState('');
  const [history, setHistory] = useState(null); // { row, events }

  const showHistory = async (row) => {
    const events = row.student_outcome_id ? await get(`/student/outcomes/${row.student_outcome_id}/events`) : [];
    setHistory({ row, events });
  };

  return (
    <Loader state={state}>
      {(rows) => {
        const courses = [...new Set(rows.map((r) => r.course_name))];
        const filtered = rows.filter((r) => (!course || r.course_name === course) && (!status || r.status === status));
        return (
          <div className="grid2 wide-left">
            <Card title={`Kazanımlar (${filtered.length})`} actions={
              <>
                <select value={course} onChange={(e) => setCourse(e.target.value)}>
                  <option value="">Tüm dersler</option>
                  {courses.map((c) => <option key={c}>{c}</option>)}
                </select>
                <select value={status} onChange={(e) => setStatus(e.target.value)}>
                  <option value="">Tüm durumlar</option>
                  {['not_started', 'in_progress', 'learned', 'review_needed'].map((s) =>
                    <option key={s} value={s}>{STATUS_LABELS[s]}</option>)}
                </select>
              </>
            }>
              <Table rows={filtered} rowKey={(r) => r.outcome_id} columns={[
                { key: 'course_name', label: 'Ders' },
                { key: 'topic_name', label: 'Konu' },
                { key: 'description', label: 'Kazanım', render: (r) => <><b>{r.code}</b> {r.description}</> },
                { key: 'status', label: 'Durum', render: (r) => <Badge value={r.status} /> },
                { key: 'h', label: '', render: (r) => <button onClick={() => showHistory(r)}>Geçmiş</button> },
              ]} />
            </Card>
            <Card title="Değişiklik geçmişi">
              {!history ? <p className="muted">Bir kazanımın "Geçmiş" düğmesine tıklayın.</p> : (
                <>
                  <p><b>{history.row.code}</b> {history.row.description}</p>
                  <Table rows={history.events} empty="Bu kazanımda henüz değişiklik yok." columns={[
                    { key: 'occurred_at', label: 'Tarih', render: (r) => fmtDateTime(r.occurred_at) },
                    { key: 'change', label: 'Değişiklik', render: (r) => <><Badge value={r.old_status} /> → <Badge value={r.new_status} /></> },
                    { key: 'source', label: 'Kaynak', render: (r) => r.source === 'coach' ? 'Koç' : 'Plan maddesi' },
                  ]} />
                </>
              )}
            </Card>
          </div>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Denemeler: sonuç girme (TRANSACTION 2) ve netlerin zaman içindeki değişimi
// ---------------------------------------------------------------------------
export function Exams() {
  const state = useLoad(() => get('/student/exams'));
  const courses = useLoad(() => get('/catalog/courses'));
  const [detail, setDetail] = useState(null);

  return (
    <Loader state={state}>
      {(d) => {
        // Grafik için: ders başına net serisi
        const byCourse = {};
        d.netTrend.forEach((r) => {
          (byCourse[r.course_name] ||= []).push({ x: r.taken_on, y: r.net });
        });
        return (
          <>
            <Loader state={courses}>
              {(cs) => <NewExamForm courses={cs} onSaved={state.reload} />}
            </Loader>
            <Card title="Ders bazında netler (son 10 deneme)">
              <LineChart series={Object.entries(byCourse).map(([name, points]) => ({ name, points }))} />
            </Card>
            <div className="grid2">
              <Card title="Denemelerim">
                <Table rows={d.exams} rowKey={(r) => r.id} columns={[
                  { key: 'taken_on', label: 'Tarih', render: (r) => fmtDate(r.taken_on) },
                  { key: 'exam_type', label: 'Tür' },
                  { key: 'total_net', label: 'Toplam net', align: 'right', render: (r) => fmtNum(r.total_net, 2) },
                  { key: 'd', label: '', render: (r) => (
                    <button onClick={async () => setDetail({ exam: r, rows: await get('/student/exams/' + r.id) })}>Detay</button>
                  ) },
                ]} />
              </Card>
              <Card title="Deneme detayı">
                {!detail ? <p className="muted">Bir denemenin "Detay" düğmesine tıklayın.</p> : (
                  <>
                    <p>{detail.exam.exam_type} · {fmtDate(detail.exam.taken_on)}</p>
                    <Table rows={detail.rows} columns={[
                      { key: 'course_name', label: 'Ders' },
                      { key: 'correct', label: 'D', align: 'right' },
                      { key: 'incorrect', label: 'Y', align: 'right' },
                      { key: 'blank', label: 'B', align: 'right' },
                      { key: 'net', label: 'Net', align: 'right', render: (r) => fmtNum(r.net, 2) },
                    ]} />
                  </>
                )}
              </Card>
            </div>
          </>
        );
      }}
    </Loader>
  );
}

function NewExamForm({ courses, onSaved }) {
  const [examType, setExamType] = useState('TYT');
  const [takenOn, setTakenOn] = useState(new Date().toISOString().slice(0, 10));
  const [values, setValues] = useState({}); // courseId -> { correct, incorrect, blank }
  const { notice, run } = useAction();
  const list = courses.filter((c) => c.exam_type === examType);

  const set = (id, field, v) => setValues({ ...values, [id]: { ...values[id], [field]: v } });

  const save = () => run(() => post('/student/exams', {
    examType,
    takenOn,
    results: list.map((c) => ({
      courseId: c.id,
      correct: Number(values[c.id]?.correct || 0),
      incorrect: Number(values[c.id]?.incorrect || 0),
      blank: Number(values[c.id]?.blank || 0),
    })),
  }), () => { setValues({}); onSaved(); });

  return (
    <Card title="Yeni deneme sonucu gir">
      <div className="toolbar">
        <label>Tür
          <select value={examType} onChange={(e) => { setExamType(e.target.value); setValues({}); }}>
            <option>TYT</option><option>AYT</option>
          </select>
        </label>
        <label>Tarih<input type="date" value={takenOn} onChange={(e) => setTakenOn(e.target.value)} /></label>
      </div>
      <Table rows={list} rowKey={(c) => c.id} columns={[
        { key: 'name', label: 'Ders' },
        { key: 'question_count', label: 'Soru', align: 'right' },
        ...['correct', 'incorrect', 'blank'].map((f) => ({
          key: f, label: { correct: 'Doğru', incorrect: 'Yanlış', blank: 'Boş' }[f],
          render: (c) => <input className="small-input" type="number" min="0" max={c.question_count}
            value={values[c.id]?.[f] ?? ''} onChange={(e) => set(c.id, f, e.target.value)} />,
        })),
        { key: 'sum', label: 'Toplam', align: 'right', render: (c) => {
          const v = values[c.id] || {};
          const sum = Number(v.correct || 0) + Number(v.incorrect || 0) + Number(v.blank || 0);
          return <span className={sum === c.question_count ? 'ok' : 'warn'}>{sum} / {c.question_count}</span>;
        } },
      ]} />
      <p className="muted small">Her ders için doğru + yanlış + boş, dersin soru sayısına eşit olmalı.
        Bir ders bile tutmazsa deneme hiç kaydedilmez (transaction geri alınır).</p>
      <Notice notice={notice} />
      <button className="primary" onClick={save}>Denemeyi kaydet</button>
    </Card>
  );
}

// ---------------------------------------------------------------------------
// Geri Bildirimler
// ---------------------------------------------------------------------------
export function Feedback() {
  const state = useLoad(() => get('/student/feedback'));
  return (
    <Loader state={state}>
      {(rows) => rows.length === 0 ? <p className="muted">Henüz geri bildirim yok.</p> : (
        <div className="feed">
          {rows.map((f) => (
            <Card key={f.id}>
              <p>{f.body}</p>
              <p className="muted small">{f.coach_name} · {fmtDateTime(f.created_at)}</p>
            </Card>
          ))}
        </div>
      )}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Profil
// ---------------------------------------------------------------------------
export function Profile() {
  const state = useLoad(() => get('/student/profile'));
  return (
    <Loader state={state}>
      {(p) => (
        <Card>
          <dl className="dl">
            <dt>Ad soyad</dt><dd>{p.display_name}</dd>
            <dt>E-posta</dt><dd>{p.email}</dd>
            <dt>Sınav döngüsü</dt><dd>{p.exam_year} YKS ({STATUS_LABELS[p.cycle_status] || p.cycle_status})</dd>
            <dt>Koç</dt><dd>{p.coach_name || 'Atanmamış'}{p.coach_since && ` (${fmtDate(p.coach_since)} tarihinden beri)`}</dd>
            <dt>Kayıt tarihi</dt><dd>{fmtDate(p.created_at)}</dd>
          </dl>
        </Card>
      )}
    </Loader>
  );
}
