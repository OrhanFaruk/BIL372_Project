// Uygulama iskeleti: giriş ekranı + role göre menü (ara rapor bölüm 4).
import { useEffect, useState } from 'react';
import {
  AppShell, Avatar, Box, Burger, Button, Center, Divider, Group, Loader, NavLink, Paper, PasswordInput,
  Stack, Text, TextInput, Title,
} from '@mantine/core';
import { useDisclosure } from '@mantine/hooks';
import {
  IconBook2, IconCalendarWeek, IconChartLine, IconClipboardCheck, IconHistory, IconHome, IconLogout,
  IconMessage, IconReportAnalytics, IconSchool, IconTargetArrow, IconUser, IconUserSearch, IconUsers,
  IconUsersGroup, IconArrowsExchange,
} from '@tabler/icons-react';
import { get, post } from './api.js';
import * as Student from './pages/StudentPages.jsx';
import * as Coach from './pages/CoachPages.jsx';
import * as Admin from './pages/AdminPages.jsx';
import { STATUS_LABELS } from './ui.jsx';

// Ara rapordaki menü tabloları birebir: rol -> [menü adı, sayfa bileşeni, simge]
const MENUS = {
  student: [
    ['Ana Sayfa', Student.Home, IconHome],
    ['Planım', Student.MyPlan, IconCalendarWeek],
    ['Çalışma Geçmişi', Student.History, IconHistory],
    ['Kazanımlar', Student.Outcomes, IconTargetArrow],
    ['Denemeler', Student.Exams, IconClipboardCheck],
    ['Geri Bildirimler', Student.Feedback, IconMessage],
    ['Profil', Student.Profile, IconUser],
  ],
  coach: [
    ['Öğrencilerim', Coach.MyStudents, IconUsersGroup],
    ['Öğrenci Detayı', Coach.StudentDetail, IconUserSearch],
    ['Haftalık Plan', Coach.WeeklyPlan, IconCalendarWeek],
    ['Deneme Analizi', Coach.ExamAnalysis, IconChartLine],
    ['Kazanım Takibi', Coach.OutcomeTracking, IconTargetArrow],
    ['Geri Bildirim', Coach.FeedbackPage, IconMessage],
  ],
  admin: [
    ['Kullanıcılar', Admin.Users, IconUsers],
    ['Koç Atamaları', Admin.Assignments, IconArrowsExchange],
    ['Müfredat', Admin.Curriculum, IconBook2],
    ['Raporlar', Admin.Reports, IconReportAnalytics],
  ],
};

export default function App() {
  const [user, setUser] = useState(undefined); // undefined = kontrol ediliyor, null = giriş yok
  const [page, setPage] = useState(0);
  // Koç panelinde sayfalar arası seçili öğrenci (ör. listeden detaya geçiş)
  const [selectedStudent, setSelectedStudent] = useState(null);
  const [opened, { toggle, close }] = useDisclosure(); // dar ekranda menü

  useEffect(() => {
    get('/auth/me').then(setUser).catch(() => setUser(null));
  }, []);

  if (user === undefined) return <Center h="100vh"><Loader /></Center>;
  if (user === null) return <Login onLogin={(u) => { setUser(u); setPage(0); }} />;

  const menu = MENUS[user.role];
  const Page = menu[page][1];
  const go = (name, studentId) => {
    if (studentId !== undefined) setSelectedStudent(studentId);
    const i = menu.findIndex(([n]) => n === name);
    if (i >= 0) setPage(i);
  };

  const logout = async () => {
    await post('/auth/logout').catch(() => {});
    setUser(null);
    setSelectedStudent(null);
  };

  return (
    <AppShell header={{ height: 56, collapsed: false }} navbar={{ width: 240, breakpoint: 'sm', collapsed: { mobile: !opened } }}
      padding="lg">
      <AppShell.Header>
        <Group h="100%" px="md" justify="space-between">
          <Group gap="sm">
            <Burger opened={opened} onClick={toggle} hiddenFrom="sm" size="sm" />
            <IconSchool size={26} color="var(--mantine-color-indigo-6)" />
            <Text fw={700} size="lg">YKS Koçluk</Text>
            <Text size="sm" c="dimmed" visibleFrom="xs">· {STATUS_LABELS[user.role]} paneli</Text>
          </Group>
          <Group gap="sm">
            <Avatar color="indigo" radius="xl" size="sm">{user.displayName.slice(0, 1)}</Avatar>
            <Box visibleFrom="sm">
              <Text size="sm" fw={500} lh={1.2}>{user.displayName}</Text>
              <Text size="xs" c="dimmed" lh={1.2}>{user.email}</Text>
            </Box>
            <Button variant="subtle" color="gray" size="xs" leftSection={<IconLogout size={16} />} onClick={logout}>Çıkış</Button>
          </Group>
        </Group>
      </AppShell.Header>

      <AppShell.Navbar p="sm">
        {menu.map(([name, , Icon], i) => (
          <NavLink key={name} label={name} active={i === page} leftSection={<Icon size={18} stroke={1.6} />}
            onClick={() => { setPage(i); close(); }} variant="filled" style={{ borderRadius: 8 }} mb={2} />
        ))}
      </AppShell.Navbar>

      <AppShell.Main className="main">
        <Title order={2} mb="lg">{menu[page][0]}</Title>
        <Page user={user} go={go} studentId={selectedStudent} setStudentId={setSelectedStudent} />
      </AppShell.Main>
    </AppShell>
  );
}

function Login({ onLogin }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(false);

  const submit = async (e) => {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      onLogin(await post('/auth/login', { email, password }));
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  };

  const demo = (mail) => { setEmail(mail); setPassword('Demo1234!'); };

  return (
    <Center mih="100vh" className="login-bg" p="md">
      <Paper withBorder shadow="md" radius="lg" p="xl" w={380} component="form" onSubmit={submit}>
        <Group gap="xs" mb={4}>
          <IconSchool size={30} color="var(--mantine-color-indigo-6)" />
          <Title order={2}>YKS Koçluk</Title>
        </Group>
        <Text c="dimmed" size="sm" mb="lg">Koçluk ve çalışma takip sistemi</Text>
        <Stack>
          <TextInput label="E-posta" value={email} onChange={(e) => setEmail(e.target.value)} autoFocus />
          <PasswordInput label="Şifre" value={password} onChange={(e) => setPassword(e.target.value)} />
          {error && <Text c="red" size="sm">{error}</Text>}
          <Button type="submit" loading={loading} fullWidth>Giriş yap</Button>
        </Stack>
        <Divider my="lg" label="Demo hesapları (şifre: Demo1234!)" labelPosition="center" />
        <Group grow gap="xs">
          <Button variant="light" size="xs" onClick={() => demo('ogrenci@yks.test')}>Öğrenci</Button>
          <Button variant="light" size="xs" onClick={() => demo('koc@yks.test')}>Koç</Button>
          <Button variant="light" size="xs" onClick={() => demo('admin@yks.test')}>Admin</Button>
        </Group>
      </Paper>
    </Center>
  );
}
