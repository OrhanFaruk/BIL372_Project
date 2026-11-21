// HAFTA PANOSU — öğrencinin "Planım" ve koçun "Haftalık Plan" sayfalarında ortak kullanılır.
// 7 sütun (Pazartesi → Pazar). Her sütunda o güne ait plan maddeleri kart olarak durur;
// bir güne birden fazla madde düşebilir.
//   Öğrenci: açık karttaki "Tamamla" ile gerçekleşen dakika/soru girer (Transaction 1).
//   Koç    : taslak plan için her güne "+ Görev Ekle", kart menüsünden "Sil".
import { useState } from 'react';
import {
  ActionIcon, Badge, Box, Button, Group, Menu, Modal, NumberInput, Paper, ScrollArea, Select, Stack, Text,
} from '@mantine/core';
import { IconCheck, IconClockHour4, IconDots, IconPlus, IconTrash } from '@tabler/icons-react';
import { DAY_LONG, addDays, courseColor, fmtDuration, toIso } from './ui.jsx';

/**
 * @param weekStart   haftanın pazartesisi (YYYY-MM-DD)
 * @param items       plan maddeleri (due_date, course_name, exam_type, code, description, target_minutes, status, ...)
 * @param mode        'student' | 'coach'
 * @param editable    koç için: plan taslak mı (madde eklenip silinebilir mi)
 * @param outcomes    koç için: madde eklerken seçilecek kazanım listesi
 * @param onComplete  öğrenci: (item, {actualMinutes, actualQuestions}) => Promise<boolean>
 * @param onAdd       koç: (dueDate, {outcomeId, targetMinutes}) => Promise<boolean>
 * @param onDelete    koç: (item) => void
 */
export default function WeekBoard({ weekStart, items, mode, editable, outcomes = [], onComplete, onAdd, onDelete }) {
  const today = toIso(new Date());
  const [completing, setCompleting] = useState(null); // tamamlanacak madde
  const [addingDay, setAddingDay] = useState(null);   // görev eklenecek gün (YYYY-MM-DD)

  return (
    <>
      <ScrollArea type="auto" offsetScrollbars>
        <div className="week-board">
          {DAY_LONG.map((dayName, d) => {
            const date = addDays(weekStart, d);
            const dayItems = items.filter((i) => i.due_date === date);
            const done = dayItems.filter((i) => i.status === 'completed').length;
            const minutes = dayItems.reduce((s, i) => s + i.target_minutes, 0);
            return (
              <Paper key={date} withBorder radius="md" className={'day-col' + (date === today ? ' is-today' : '')}>
                <Box className="day-head">
                  <Text size="sm" fw={600}>{dayName}</Text>
                  <Text fz={28} fw={700} lh={1.1}>{Number(date.slice(8))}</Text>
                  <Text size="xs" c="dimmed">Toplam süre: {fmtDuration(minutes)}</Text>
                  {dayItems.length > 0 && <Text size="xs" c="dimmed">{done}/{dayItems.length} tamamlandı</Text>}
                </Box>

                <Stack gap={8} p={8}>
                  {mode === 'coach' && editable && (
                    <Button variant="light" size="xs" leftSection={<IconPlus size={14} />} onClick={() => setAddingDay(date)}
                      className="dashed-btn">Görev Ekle</Button>
                  )}
                  {dayItems.length === 0 && <Text size="xs" c="dimmed" ta="center" py="md">Görev yok</Text>}
                  {dayItems.map((item) => (
                    <TaskCard key={item.id} item={item} overdue={item.status === 'open' && date < today}
                      mode={mode} editable={editable}
                      onComplete={() => setCompleting(item)} onDelete={() => onDelete(item)} />
                  ))}
                </Stack>
              </Paper>
            );
          })}
        </div>
      </ScrollArea>

      {completing && (
        <CompleteModal item={completing} onClose={() => setCompleting(null)}
          onSubmit={async (values) => { if (await onComplete(completing, values)) setCompleting(null); }} />
      )}
      {addingDay && (
        <AddModal date={addingDay} outcomes={outcomes} onClose={() => setAddingDay(null)}
          onSubmit={async (values) => { if (await onAdd(addingDay, values)) setAddingDay(null); }} />
      )}
    </>
  );
}

/** Tek bir plan maddesi kartı. */
function TaskCard({ item, overdue, mode, editable, onComplete, onDelete }) {
  const color = courseColor(item.course_name);
  const completed = item.status === 'completed';
  return (
    <Paper radius="md" p="sm" withBorder className={'task-card' + (completed ? ' is-done' : '')}
      style={{ borderLeft: `4px solid var(--mantine-color-${color}-5)` }}>
      <Group justify="space-between" wrap="nowrap" gap={4}>
        <Text size="xs" fw={700} c={`${color}.7`}>{item.exam_type} · {item.course_name}</Text>
        {mode === 'coach' && editable && (
          <Menu position="bottom-end" withinPortal>
            <Menu.Target>
              <ActionIcon variant="subtle" color="gray" size="sm" aria-label="Seçenekler"><IconDots size={16} /></ActionIcon>
            </Menu.Target>
            <Menu.Dropdown>
              <Menu.Item color="red" leftSection={<IconTrash size={14} />} onClick={onDelete}>Sil</Menu.Item>
            </Menu.Dropdown>
          </Menu>
        )}
        {completed && <IconCheck size={18} color="var(--mantine-color-teal-6)" />}
      </Group>
      <Text size="sm" fw={500} mt={4} lh={1.35}>{item.description}</Text>
      <Group gap={6} mt={6}>
        <Badge size="xs" variant="default">{item.code}</Badge>
        {overdue && <Badge size="xs" color="red" variant="light">Gecikti</Badge>}
      </Group>
      <Group gap={4} mt={8} wrap="nowrap">
        <IconClockHour4 size={14} color="var(--mantine-color-dimmed)" />
        <Text size="xs" c="dimmed">
          {completed ? `${item.actual_minutes} dk · ${item.actual_questions} soru` : `${item.target_minutes} dk hedef`}
        </Text>
      </Group>
      {mode === 'student' && !completed && (
        <Button size="compact-sm" variant="light" fullWidth mt={8} onClick={onComplete}>Tamamla</Button>
      )}
    </Paper>
  );
}

/** Öğrenci: maddeyi tamamlama penceresi. */
function CompleteModal({ item, onClose, onSubmit }) {
  const [minutes, setMinutes] = useState(item.target_minutes);
  const [questions, setQuestions] = useState(0);
  return (
    <Modal opened onClose={onClose} title="Görevi tamamla" centered>
      <Text size="sm" fw={600}>{item.exam_type} · {item.course_name}</Text>
      <Text size="sm" c="dimmed" mb="md">{item.code} — {item.description}</Text>
      <Group grow>
        <NumberInput label="Gerçekleşen süre (dk)" min={1} value={minutes} onChange={setMinutes} />
        <NumberInput label="Çözülen soru" min={0} value={questions} onChange={setQuestions} />
      </Group>
      <Group justify="flex-end" mt="lg">
        <Button variant="default" onClick={onClose}>Vazgeç</Button>
        <Button onClick={() => onSubmit({ actualMinutes: Number(minutes), actualQuestions: Number(questions) })}>Kaydet</Button>
      </Group>
    </Modal>
  );
}

/** Koç: güne görev ekleme penceresi. */
function AddModal({ date, outcomes, onClose, onSubmit }) {
  const [outcomeId, setOutcomeId] = useState(null);
  const [minutes, setMinutes] = useState(60);
  const day = DAY_LONG[(new Date(date + 'T00:00:00').getDay() + 6) % 7];
  const data = outcomes.map((o) => ({
    value: String(o.id),
    label: `${o.exam_type} ${o.course_name} — ${o.code} ${o.description}`,
  }));
  return (
    <Modal opened onClose={onClose} title={`${day} gününe görev ekle`} centered size="lg">
      <Select label="Kazanım" placeholder="Ders, konu veya kod yazarak arayın" searchable data={data}
        value={outcomeId} onChange={setOutcomeId} maxDropdownHeight={280} nothingFoundMessage="Bulunamadı" />
      <NumberInput label="Hedef süre (dk)" min={5} step={15} mt="md" value={minutes} onChange={setMinutes} />
      <Group justify="flex-end" mt="lg">
        <Button variant="default" onClick={onClose}>Vazgeç</Button>
        <Button disabled={!outcomeId}
          onClick={() => onSubmit({ outcomeId: Number(outcomeId), targetMinutes: Number(minutes) })}>Ekle</Button>
      </Group>
    </Modal>
  );
}
