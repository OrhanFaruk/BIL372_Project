// KOÇ PANELİ — ara rapor 4.2
// Backend: CoachController.java (/api/coach/...). 5 analitik sorgu bu sayfalarda görünür:
//   S5 Öğrencilerim listesi, S1 düşük tamamlama uyarısı, S2 Deneme Analizi,
//   S3 ve S4 Kazanım Takibi.
import { useState } from 'react';
import { ActionIcon, Button, Group, Select, Text } from '@mantine/core';
import { IconChevronLeft, IconChevronRight } from '@tabler/icons-react';
import { del, get, post, put } from '../api.js';
import WeekBoard from '../WeekBoard.jsx';
import {
  Badge, Card, LineChart, Loader, Notice, Progress, Stat, Table, addDays, fmtDate, fmtDateTime, fmtDuration, fmtNum,
  mondayOf, useAction, useLoad, STATUS_LABELS,
} from '../ui.jsx';

/** Öğrenci seçim kutusu (koçun aktif öğrencileri). */
function StudentPicker({ studentId, setStudentId }) {
  const state = useLoad(() => get('/coach/students'));
  return (
    <Loader state={state}>
      {(rows) => (
        <Select className="picker" label="Öğrenci" placeholder="Öğrenci seçin veya arayın" searchable w={300}
          data={rows.map((s) => ({ value: String(s.student_id), label: s.display_name }))}
          value={studentId ? String(studentId) : null}
          onChange={(v) => setStudentId(v ? Number(v) : null)} />
      )}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Öğrencilerim: S5 (süre, portföy ortalaması, sıra) + S1 (%50 altı tamamlama)
// ---------------------------------------------------------------------------
export function MyStudents({ go }) {
  const students = useLoad(() => get('/coach/students'));
  const low = useLoad(() => get('/coach/reports/low-completion'));
  const [sort, setSort] = useState('rank');

  return (
    <Loader state={students}>
      {(rows) => {
        const lowMap = Object.fromEntries((low.data || []).map((r) => [r.student_id, r]));
        const sorted = [...rows].sort((a, b) => sort === 'name'
          ? a.display_name.localeCompare(b.display_name, 'tr')
          : sort === 'low' ? (lowMap[b.student_id] ? 1 : 0) - (lowMap[a.student_id] ? 1 : 0) || a.rank_in_portfolio - b.rank_in_portfolio
          : a.rank_in_portfolio - b.rank_in_portfolio);
        return (
          <>
            <div className="stats">
              <Stat label="Aktif öğrenci" value={rows.length} />
              <Stat label="Portföy ortalaması (son 4 hafta)" value={fmtNum(rows[0]?.portfolio_avg_minutes, 1) + ' dk'} />
              <Stat label="Tamamlama oranı %50 altında" value={(low.data || []).length} hint="S1 sorgusu" />
            </div>
            <Card title="Öğrencilerim" actions={
              <select value={sort} onChange={(e) => setSort(e.target.value)}>
                <option value="rank">Çalışma süresine göre</option>
                <option value="low">Önce düşük tamamlayanlar</option>
                <option value="name">Ada göre</option>
              </select>
            }>
              <Table rows={sorted} rowKey={(r) => r.student_id} columns={[
                { key: 'rank_in_portfolio', label: 'Sıra', align: 'right' },
                { key: 'display_name', label: 'Öğrenci' },
                { key: 'minutes', label: 'Son 4 hafta (dk)', align: 'right', render: (r) => fmtNum(r.minutes) },
                { key: 'completed_items', label: 'Tamamlanan madde', align: 'right' },
                { key: 'low', label: 'Plan tamamlama', render: (r) => lowMap[r.student_id]
                  ? <span className="warn">%{fmtNum(100 * lowMap[r.student_id].completed / lowMap[r.student_id].planned)} — düşük</span>
                  : <span className="muted">%50 üzeri</span> },
                { key: 'go', label: '', render: (r) => (
                  <span className="row-actions">
                    <button onClick={() => go('Öğrenci Detayı', r.student_id)}>Detay</button>
                    <button onClick={() => go('Haftalık Plan', r.student_id)}>Plan</button>
                  </span>
                ) },
              ]} />
            </Card>
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Öğrenci Detayı
// ---------------------------------------------------------------------------
export function StudentDetail({ studentId, setStudentId, go }) {
  return (
    <>
      <StudentPicker studentId={studentId} setStudentId={setStudentId} />
      {studentId && <StudentDetailBody key={studentId} studentId={studentId} go={go} />}
    </>
  );
}

function StudentDetailBody({ studentId, go }) {
  const state = useLoad(() => get('/coach/students/' + studentId), [studentId]);
  return (
    <Loader state={state}>
      {(d) => {
        const summary = Object.fromEntries(d.outcomeSummary.map((r) => [r.status, r.count]));
        return (
          <>
            <div className="stats">
              <Stat label="E-posta" value={<span className="small">{d.profile.email}</span>} />
              <Stat label="Öğrenilen kazanım" value={summary.learned || 0} hint={`Tekrar gerekli: ${summary.review_needed || 0}`} />
              <Stat label="Son deneme neti" value={d.exams[0] ? fmtNum(d.exams[0].total_net, 2) : '—'}
                hint={d.exams[0] && `${d.exams[0].exam_type} · ${fmtDate(d.exams[0].taken_on)}`} />
              <Stat label="Koçluk başlangıcı" value={<span className="small">{fmtDate(d.profile.assigned_since)}</span>} />
            </div>
            <div className="grid2">
              <Card title="Haftalık planlar ve gerçekleşen" actions={<button onClick={() => go('Haftalık Plan')}>Plan düzenle</button>}>
                <Table rows={d.weeks} columns={[
                  { key: 'week_start', label: 'Hafta', render: (r) => fmtDate(r.week_start) },
                  { key: 'status', label: 'Plan', render: (r) => <Badge value={r.status} /> },
                  { key: 'p', label: 'Tamamlama', render: (r) => <Progress value={(100 * r.completed_items) / (r.planned_items || 1)} /> },
                  { key: 'mins', label: 'Dakika (gerçek / hedef)', render: (r) => `${r.actual_minutes} / ${r.target_minutes}` },
                ]} />
              </Card>
              <Card title="Son denemeler">
                <LineChart height={180} series={[{ name: 'Toplam net', points: [...d.exams].reverse().map((e) => ({ x: e.taken_on, y: e.total_net })) }]} />
                <Table rows={d.exams} columns={[
                  { key: 'taken_on', label: 'Tarih', render: (r) => fmtDate(r.taken_on) },
                  { key: 'exam_type', label: 'Tür' },
                  { key: 'total_net', label: 'Net', align: 'right', render: (r) => fmtNum(r.total_net, 2) },
                ]} />
              </Card>
            </div>
            <Card title="Kazanım durumları">
              <Table rows={d.outcomeSummary} columns={[
                { key: 'status', label: 'Durum', render: (r) => <Badge value={r.status} /> },
                { key: 'count', label: 'Kazanım', align: 'right' },
              ]} />
            </Card>
            <Card title="Son geri bildirimler" actions={<button onClick={() => go('Geri Bildirim')}>Yeni yaz</button>}>
              <Table rows={d.feedback} columns={[
                { key: 'created_at', label: 'Tarih', render: (r) => fmtDateTime(r.created_at) },
                { key: 'body', label: 'Metin' },
              ]} />
            </Card>
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Haftalık Plan: plan oluşturma, güne görev ekleme/silme, yayımlama (hafta panosu)
// ---------------------------------------------------------------------------
export function WeeklyPlan({ studentId, setStudentId }) {
  const [week, setWeek] = useState(mondayOf());
  return (
    <>
      <Group align="flex-end" mb="md" gap="lg">
        <StudentPicker studentId={studentId} setStudentId={setStudentId} />
        <Group gap="xs" mb={14}>
          <ActionIcon variant="default" size="lg" onClick={() => setWeek(addDays(week, -7))} aria-label="Önceki hafta">
            <IconChevronLeft size={18} />
          </ActionIcon>
          <Text fw={600} w={170} ta="center">{fmtDate(week)} haftası</Text>
          <ActionIcon variant="default" size="lg" onClick={() => setWeek(addDays(week, 7))} aria-label="Sonraki hafta">
            <IconChevronRight size={18} />
          </ActionIcon>
        </Group>
      </Group>
      {studentId
        ? <PlanEditor key={studentId + week} studentId={studentId} week={week} />
        : <Card><Text c="dimmed">Plan görmek için bir öğrenci seçin.</Text></Card>}
    </>
  );
}

function PlanEditor({ studentId, week }) {
  const state = useLoad(() => get(`/coach/students/${studentId}/plan?week=${week}`), [studentId, week]);
  const outcomes = useLoad(() => get('/catalog/outcomes'));
  const { run } = useAction();

  const addItem = (dueDate, values, planId) =>
    run(() => post(`/coach/plans/${planId}/items`, { ...values, dueDate }), state.reload);

  return (
    <Loader state={state}>
      {(d) => {
        if (!d.plan) {
          return (
            <Card>
              <Text c="dimmed" mb="sm">Bu hafta için plan yok.</Text>
              <Button onClick={() => run(() => post(`/coach/students/${studentId}/plans`, { weekStart: week }), state.reload)}>
                Taslak plan oluştur
              </Button>
            </Card>
          );
        }
        const draft = d.plan.status === 'draft';
        const total = d.items.reduce((s, i) => s + i.target_minutes, 0);
        return (
          <>
            <Group justify="space-between" mb="sm">
              <Group gap="sm">
                <Badge value={d.plan.status} />
                <Text size="sm" c="dimmed">{d.items.length} görev · haftalık toplam {fmtDuration(total)}</Text>
              </Group>
              {draft
                ? <Button onClick={() => run(() => post(`/coach/plans/${d.plan.id}/publish`), state.reload)}>Yayımla</Button>
                : <Text size="sm" c="dimmed">Yayımlanmış plan değiştirilemez.</Text>}
            </Group>
            <WeekBoard weekStart={week} items={d.items} mode="coach" editable={draft}
              outcomes={outcomes.data || []}
              onAdd={(dueDate, values) => addItem(dueDate, values, d.plan.id)}
              onDelete={(item) => run(() => del(`/coach/plan-items/${item.id}`), state.reload)} />
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Deneme Analizi — S2: ders bazında son üç net ve bir öncekine göre değişim
// ---------------------------------------------------------------------------
export function ExamAnalysis({ studentId, setStudentId }) {
  const state = useLoad(() => get('/coach/reports/exam-trend'));
  return (
    <Loader state={state}>
      {(rows) => {
        const students = [...new Map(rows.map((r) => [r.student_id, r.display_name])).entries()];
        const sid = studentId && students.some(([id]) => id === studentId) ? studentId : students[0]?.[0];
        const mine = rows.filter((r) => r.student_id === sid);
        return (
          <>
            <label className="picker">Öğrenci
              <select value={sid || ''} onChange={(e) => setStudentId(Number(e.target.value))}>
                {students.map(([id, name]) => <option key={id} value={id}>{name}</option>)}
              </select>
            </label>
            <Card title="Ders bazında son 3 deneme">
              <Table rows={mine} columns={[
                { key: 'course_name', label: 'Ders' },
                { key: 'taken_on', label: 'Tarih', render: (r) => fmtDate(r.taken_on) },
                { key: 'net', label: 'Net', align: 'right', render: (r) => fmtNum(r.net, 2) },
                { key: 'change_from_previous', label: 'Önceki denemeye göre', align: 'right', render: (r) =>
                  r.change_from_previous === null ? <span className="muted">—</span>
                    : <span className={r.change_from_previous >= 0 ? 'ok' : 'warn'}>
                        {r.change_from_previous >= 0 ? '▲ +' : '▼ '}{fmtNum(r.change_from_previous, 2)}
                      </span> },
              ]} />
            </Card>
            <p className="muted small">Kaynak: S2 sorgusu (pencere fonksiyonları: ROW_NUMBER ve LAG).</p>
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Kazanım Takibi — S3, S4 ve öğrenci bazında durum belirleme (TRANSACTION 4)
// ---------------------------------------------------------------------------
export function OutcomeTracking({ studentId, setStudentId }) {
  const review = useLoad(() => get('/coach/reports/review-needed'));
  const overdue = useLoad(() => get('/coach/reports/overdue'));
  return (
    <>
      <div className="grid2">
        <Card title="Birden fazla öğrencide tekrar gereken kazanımlar (S3)">
          <Loader state={review}>
            {(rows) => <Table rows={rows} columns={[
              { key: 'course_name', label: 'Ders' },
              { key: 'description', label: 'Kazanım', render: (r) => <><b>{r.code}</b> {r.description}</> },
              { key: 'students_needing_review', label: 'Öğrenci', align: 'right' },
            ]} />}
          </Loader>
        </Card>
        <Card title="Geciken ve hiç tamamlanmamış kazanımlar (S4)">
          <Loader state={overdue}>
            {(rows) => <Table rows={rows.slice(0, 30)} columns={[
              { key: 'display_name', label: 'Öğrenci' },
              { key: 'description', label: 'Kazanım', render: (r) => <><b>{r.code}</b> {r.description}</> },
              { key: 'overdue_items', label: 'Geciken madde', align: 'right' },
            ]} />}
          </Loader>
          {overdue.data && overdue.data.length > 30 && <p className="muted small">İlk 30 satır gösteriliyor (toplam {overdue.data.length}).</p>}
        </Card>
      </div>
      <Card title="Öğrencinin kazanım durumlarını belirle">
        <StudentPicker studentId={studentId} setStudentId={setStudentId} />
        {studentId && <OutcomeEditor key={studentId} studentId={studentId} onChange={review.reload} />}
      </Card>
    </>
  );
}

function OutcomeEditor({ studentId, onChange }) {
  const state = useLoad(() => get(`/coach/students/${studentId}/outcomes`), [studentId]);
  const { notice, run } = useAction();
  const [course, setCourse] = useState('');
  return (
    <Loader state={state}>
      {(rows) => {
        const courses = [...new Set(rows.map((r) => r.course_name))];
        const shown = rows.filter((r) => !course || r.course_name === course);
        return (
          <>
            <div className="toolbar">
              <select value={course} onChange={(e) => setCourse(e.target.value)}>
                <option value="">Tüm dersler</option>
                {courses.map((c) => <option key={c}>{c}</option>)}
              </select>
            </div>
            <Notice notice={notice} />
            <Table rows={shown} rowKey={(r) => r.outcome_id} columns={[
              { key: 'course_name', label: 'Ders' },
              { key: 'topic_name', label: 'Konu' },
              { key: 'description', label: 'Kazanım', render: (r) => <><b>{r.code}</b> {r.description}</> },
              { key: 'status', label: 'Durum', render: (r) => (
                <select value={r.status} onChange={(e) => run(
                  () => put(`/coach/students/${studentId}/outcomes/${r.outcome_id}`, { status: e.target.value }),
                  () => { state.reload(); onChange(); })}>
                  {['not_started', 'in_progress', 'learned', 'review_needed'].map((s) =>
                    <option key={s} value={s}>{STATUS_LABELS[s]}</option>)}
                </select>
              ) },
              { key: 'updated_at', label: 'Son değişiklik', render: (r) => fmtDateTime(r.updated_at) },
            ]} />
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Geri Bildirim
// ---------------------------------------------------------------------------
export function FeedbackPage({ studentId, setStudentId }) {
  const [text, setText] = useState('');
  const { notice, run } = useAction();
  const [refresh, setRefresh] = useState(0);
  return (
    <>
      <StudentPicker studentId={studentId} setStudentId={setStudentId} />
      {studentId && (
        <>
          <Card title="Yeni geri bildirim">
            <textarea rows="4" value={text} onChange={(e) => setText(e.target.value)}
              placeholder="Örn. Bu hafta paragraf sorularında süre yönetimine odaklanalım." />
            <Notice notice={notice} />
            <button className="primary" disabled={!text.trim()} onClick={() => run(
              () => post(`/coach/students/${studentId}/feedback`, { body: text }),
              () => { setText(''); setRefresh(refresh + 1); })}>Gönder</button>
          </Card>
          <RecentFeedback key={studentId + '-' + refresh} studentId={studentId} />
        </>
      )}
    </>
  );
}

function RecentFeedback({ studentId }) {
  const state = useLoad(() => get('/coach/students/' + studentId), [studentId]);
  return (
    <Card title="Son gönderilenler">
      <Loader state={state}>
        {(d) => <Table rows={d.feedback} columns={[
          { key: 'created_at', label: 'Tarih', render: (r) => fmtDateTime(r.created_at) },
          { key: 'body', label: 'Metin' },
        ]} />}
      </Loader>
    </Card>
  );
}
