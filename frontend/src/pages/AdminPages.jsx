// ADMIN PANELİ — ara rapor 4.3
// Backend: AdminController.java (/api/admin/...)
import { useState } from 'react';
import { del, get, patch, post } from '../api.js';
import { Badge, Card, Loader, Notice, Stat, Table, fmtDate, fmtDateTime, fmtNum, useAction, useLoad } from '../ui.jsx';

// ---------------------------------------------------------------------------
// Kullanıcılar: hesap açma ve pasifleştirme
// ---------------------------------------------------------------------------
export function Users({ user }) {
  const [role, setRole] = useState('');
  const [q, setQ] = useState('');
  const [query, setQuery] = useState({ role: '', q: '' });
  const state = useLoad(() => get(`/admin/users?role=${query.role}&q=${encodeURIComponent(query.q)}`), [query]);
  const { notice, run } = useAction();
  const empty = { email: '', password: '', role: 'student', displayName: '', specialty: '' };
  const [form, setForm] = useState(empty);

  return (
    <>
      <Card title="Yeni hesap">
        <div className="form-row">
          <select value={form.role} onChange={(e) => setForm({ ...form, role: e.target.value })}>
            <option value="student">Öğrenci</option>
            <option value="coach">Koç</option>
          </select>
          <input placeholder="Ad soyad" value={form.displayName} onChange={(e) => setForm({ ...form, displayName: e.target.value })} />
          <input placeholder="E-posta" value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} />
          <input placeholder="Şifre (en az 8)" type="password" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} />
          {form.role === 'coach' && (
            <input placeholder="Uzmanlık (ör. Matematik)" value={form.specialty} onChange={(e) => setForm({ ...form, specialty: e.target.value })} />
          )}
          <button className="primary" onClick={() => run(() => post('/admin/users', form), () => { setForm(empty); state.reload(); })}>Oluştur</button>
        </div>
        <Notice notice={notice} />
      </Card>
      <Card title="Kullanıcılar" actions={
        <form className="inline-form" onSubmit={(e) => { e.preventDefault(); setQuery({ role, q }); }}>
          <select value={role} onChange={(e) => setRole(e.target.value)}>
            <option value="">Tüm roller</option>
            <option value="student">Öğrenci</option>
            <option value="coach">Koç</option>
            <option value="admin">Admin</option>
          </select>
          <input placeholder="Ad veya e-posta ara" value={q} onChange={(e) => setQ(e.target.value)} />
          <button type="submit">Ara</button>
        </form>
      }>
        <Loader state={state}>
          {(rows) => (
            <>
              <Table rows={rows} rowKey={(r) => r.id} columns={[
                { key: 'id', label: 'No', align: 'right' },
                { key: 'display_name', label: 'Ad' },
                { key: 'email', label: 'E-posta' },
                { key: 'role', label: 'Rol', render: (r) => <Badge value={r.role} /> },
                { key: 'status', label: 'Durum', render: (r) => <Badge value={r.status} /> },
                { key: 'created_at', label: 'Kayıt', render: (r) => fmtDate(r.created_at) },
                { key: 'a', label: '', render: (r) => r.id !== user.id && (
                  <button onClick={() => run(() => patch(`/admin/users/${r.id}/status`,
                    { status: r.status === 'active' ? 'inactive' : 'active' }), state.reload)}>
                    {r.status === 'active' ? 'Pasifleştir' : 'Aktifleştir'}
                  </button>
                ) },
              ]} />
              {rows.length === 100 && <p className="muted small">İlk 100 kayıt gösteriliyor; aramayı daraltın.</p>}
            </>
          )}
        </Loader>
      </Card>
    </>
  );
}

// ---------------------------------------------------------------------------
// Koç Atamaları: koç atama / değiştirme (TRANSACTION 3)
// ---------------------------------------------------------------------------
export function Assignments() {
  const [q, setQ] = useState('');
  const [query, setQuery] = useState('');
  const state = useLoad(() => get('/admin/assignments?q=' + encodeURIComponent(query)), [query]);
  const coaches = useLoad(() => get('/admin/coaches'));
  const { notice, run } = useAction();
  const [choice, setChoice] = useState({}); // studentId -> coachId
  const [history, setHistory] = useState(null);

  return (
    <div className="grid2 wide-left">
      <Card title="Öğrenciler ve koçları" actions={
        <form className="inline-form" onSubmit={(e) => { e.preventDefault(); setQuery(q); }}>
          <input placeholder="Öğrenci ara" value={q} onChange={(e) => setQ(e.target.value)} />
          <button type="submit">Ara</button>
        </form>
      }>
        <Notice notice={notice} />
        <Loader state={state}>
          {(rows) => (
            <Loader state={coaches}>
              {(cs) => (
                <Table rows={rows} rowKey={(r) => r.student_id} columns={[
                  { key: 'student_name', label: 'Öğrenci', render: (r) => <>{r.student_name}<div className="muted small">{r.student_email}</div></> },
                  { key: 'coach_name', label: 'Mevcut koç', render: (r) => r.coach_name || <span className="warn">Atanmamış</span> },
                  { key: 'starts_at', label: 'Başlangıç', render: (r) => fmtDate(r.starts_at) },
                  { key: 'new', label: 'Yeni koç', render: (r) => (
                    <span className="inline-form">
                      <select value={choice[r.student_id] || ''} onChange={(e) => setChoice({ ...choice, [r.student_id]: e.target.value })}>
                        <option value="">Seçin…</option>
                        {cs.filter((c) => c.coach_id !== r.coach_id).map((c) => (
                          <option key={c.coach_id} value={c.coach_id}>{c.display_name} ({c.active_students})</option>
                        ))}
                      </select>
                      <button disabled={!choice[r.student_id]} onClick={() => run(
                        () => post('/admin/assignments', { studentId: r.student_id, coachId: Number(choice[r.student_id]) }),
                        () => { state.reload(); coaches.reload(); })}>
                        {r.coach_id ? 'Değiştir' : 'Ata'}
                      </button>
                      <button onClick={async () => setHistory({ row: r, rows: await get(`/admin/assignments/${r.student_id}/history`) })}>Geçmiş</button>
                    </span>
                  ) },
                ]} />
              )}
            </Loader>
          )}
        </Loader>
      </Card>
      <Card title="Atama geçmişi">
        {!history ? <p className="muted">Bir öğrencinin "Geçmiş" düğmesine tıklayın.</p> : (
          <>
            <p><b>{history.row.student_name}</b></p>
            <Table rows={history.rows} columns={[
              { key: 'coach_name', label: 'Koç' },
              { key: 'starts_at', label: 'Başlangıç', render: (r) => fmtDate(r.starts_at) },
              { key: 'ends_at', label: 'Bitiş', render: (r) => r.ends_at ? fmtDate(r.ends_at) : <Badge value="active" /> },
            ]} />
          </>
        )}
      </Card>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Müfredat: sınav döngüsü, ders, konu, kazanım, ön koşul
// ---------------------------------------------------------------------------
export function Curriculum() {
  const state = useLoad(() => get('/admin/curriculum'));
  const { notice, run } = useAction();
  const [courseId, setCourseId] = useState(null);
  const [f, setF] = useState({});
  const val = (k) => f[k] ?? '';
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const add = (path, body) => run(() => post('/admin/curriculum/' + path, body), () => { setF({}); state.reload(); });

  return (
    <Loader state={state}>
      {(d) => {
        const course = d.courses.find((c) => c.id === courseId) || d.courses[0];
        const topics = course ? d.topics.filter((t) => t.course_id === course.id) : [];
        const topicIds = new Set(topics.map((t) => t.id));
        const outcomes = d.outcomes.filter((o) => topicIds.has(o.topic_id));
        const outcomeIds = new Set(outcomes.map((o) => o.id));
        const prereqs = d.prerequisites.filter((p) => outcomeIds.has(p.outcome_id));
        return (
          <>
            <Notice notice={notice} />
            <div className="grid2">
              <Card title="Sınav döngüleri">
                <Table rows={d.cycles} columns={[
                  { key: 'exam_year', label: 'Yıl' },
                  { key: 'status', label: 'Durum', render: (r) => <Badge value={r.status} /> },
                ]} />
                <div className="form-row">
                  <input type="number" placeholder="Yıl" value={val('year')} onChange={set('year')} />
                  <select value={val('cycleStatus') || 'planned'} onChange={set('cycleStatus')}>
                    <option value="planned">planned</option><option value="active">active</option><option value="closed">closed</option>
                  </select>
                  <button onClick={() => add('cycles', { examYear: Number(f.year), status: f.cycleStatus || 'planned' })}>Ekle</button>
                </div>
              </Card>
              <Card title="Dersler">
                <Table rows={d.courses} rowKey={(r) => r.id} columns={[
                  { key: 'exam_type', label: 'Tür' },
                  { key: 'name', label: 'Ders', render: (r) => (
                    <button className={'link' + (course && r.id === course.id ? ' bold' : '')} onClick={() => setCourseId(r.id)}>{r.name}</button>
                  ) },
                  { key: 'question_count', label: 'Soru', align: 'right' },
                ]} />
                <div className="form-row">
                  <select value={val('cycleId')} onChange={set('cycleId')}>
                    <option value="">Döngü</option>
                    {d.cycles.map((c) => <option key={c.id} value={c.id}>{c.exam_year}</option>)}
                  </select>
                  <select value={val('examType') || 'TYT'} onChange={set('examType')}>
                    <option>TYT</option><option>AYT</option><option>YDT</option>
                  </select>
                  <input placeholder="Ders adı" value={val('courseName')} onChange={set('courseName')} />
                  <input type="number" placeholder="Soru" value={val('qc')} onChange={set('qc')} />
                  <button onClick={() => add('courses', { examCycleId: Number(f.cycleId), examType: f.examType || 'TYT', name: f.courseName, questionCount: Number(f.qc) })}>Ekle</button>
                </div>
              </Card>
            </div>
            {course && (
              <Card title={`${course.exam_type} ${course.name}: konular ve kazanımlar`}>
                <div className="form-row">
                  <input placeholder="Yeni konu adı" value={val('topicName')} onChange={set('topicName')} />
                  <button onClick={() => add('topics', { courseId: course.id, name: f.topicName })}>Konu ekle</button>
                </div>
                <div className="form-row">
                  <select value={val('topicId')} onChange={set('topicId')}>
                    <option value="">Konu</option>
                    {topics.map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
                  </select>
                  <input placeholder="Kod (ör. TYT-TEM-03-4)" value={val('code')} onChange={set('code')} />
                  <input placeholder="Açıklama" value={val('desc')} onChange={set('desc')} />
                  <button onClick={() => add('outcomes', { topicId: Number(f.topicId), code: f.code, description: f.desc })}>Kazanım ekle</button>
                </div>
                {topics.map((t) => (
                  <div key={t.id} className="topic">
                    <h4>{t.name}</h4>
                    <ul>
                      {outcomes.filter((o) => o.topic_id === t.id).map((o) => (
                        <li key={o.id}><b>{o.code}</b> {o.description}{!o.active && <span className="muted"> (pasif)</span>}</li>
                      ))}
                    </ul>
                  </div>
                ))}
                <h4>Ön koşullar (bu dersin kazanımları)</h4>
                <Table rows={prereqs} columns={[
                  { key: 'outcome_code', label: 'Kazanım' },
                  { key: 'prerequisite_code', label: 'Ön koşulu' },
                  { key: 'x', label: '', render: (r) => (
                    <button onClick={() => run(() => del(`/admin/curriculum/prerequisites?outcomeId=${r.outcome_id}&prerequisiteId=${r.prerequisite_id}`), state.reload)}>Sil</button>
                  ) },
                ]} />
                <div className="form-row">
                  <select value={val('pOut')} onChange={set('pOut')}>
                    <option value="">Kazanım</option>
                    {outcomes.map((o) => <option key={o.id} value={o.id}>{o.code}</option>)}
                  </select>
                  <span>şunu gerektirir:</span>
                  <select value={val('pPre')} onChange={set('pPre')}>
                    <option value="">Ön koşul</option>
                    {outcomes.map((o) => <option key={o.id} value={o.id}>{o.code}</option>)}
                  </select>
                  <button onClick={() => add('prerequisites', { outcomeId: Number(f.pOut), prerequisiteId: Number(f.pPre) })}>Ekle</button>
                </div>
              </Card>
            )}
          </>
        );
      }}
    </Loader>
  );
}

// ---------------------------------------------------------------------------
// Raporlar: tablo satır sayıları ve genel istatistikler
// ---------------------------------------------------------------------------
export function Reports() {
  const state = useLoad(() => get('/admin/reports'));
  return (
    <Loader state={state}>
      {(d) => (
        <>
          <div className="stats">
            <Stat label="Aktif öğrenci" value={fmtNum(d.stats.active_students)} />
            <Stat label="Aktif koç" value={fmtNum(d.stats.active_coaches)} />
            <Stat label="Son 30 günde deneme" value={fmtNum(d.stats.exams_last_30_days)} />
            <Stat label="Plan tamamlama (son 4 hafta)" value={'%' + fmtNum(d.stats.completion_rate_4_weeks, 1)} />
          </div>
          <Card title="Tablo satır sayıları">
            <Table rows={d.tableCounts} columns={[
              { key: 'table_name', label: 'Tablo', render: (r) => <code>{r.table_name}</code> },
              { key: 'row_count', label: 'Satır', align: 'right', render: (r) => fmtNum(r.row_count) },
            ]} />
            <p className="muted small">Güncelleme: {fmtDateTime(new Date().toISOString())}</p>
          </Card>
        </>
      )}
    </Loader>
  );
}
