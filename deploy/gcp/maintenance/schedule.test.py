import pathlib,re,unittest,datetime,zoneinfo
ROOT=pathlib.Path(__file__).resolve().parent
class ScheduleTest(unittest.TestCase):
 def read(self,name):
  text=(ROOT/(name+'.conf')).read_text()
  lines=[line.strip() for line in text.splitlines() if line.strip()]
  self.assertEqual(lines[0],'[Timer]')
  self.assertIn('OnCalendar=',lines)
  self.assertEqual(lines.count('OnCalendar='),1)
  calendar=[x.split('=',1)[1] for x in lines if x.startswith('OnCalendar=') and x!='OnCalendar=']
  self.assertEqual(len(calendar),1)
  self.assertLess(lines.index('OnCalendar='),lines.index('OnCalendar='+calendar[0]))
  self.assertIn('RandomizedDelaySec=5m',lines)
  self.assertIn('AccuracySec=1m',lines)
  self.assertIn('Persistent=false',lines)
  return calendar[0]
 def test_refresh_in_taiwan_offpeak_not_utc_daytime(self):
  self.assertEqual(self.read('apt-daily'),'*-*-* 03:30:00 Asia/Taipei')
 def test_install_in_taiwan_offpeak_not_utc_daytime(self):
  self.assertEqual(self.read('apt-daily-upgrade'),'*-*-* 04:00:00 Asia/Taipei')
 def test_conversion_and_separation(self):
  tz=zoneinfo.ZoneInfo('Asia/Taipei')
  refresh=datetime.datetime(2026,12,4,3,30,tzinfo=tz)
  install=datetime.datetime(2026,12,4,4,0,tzinfo=tz)
  self.assertEqual(refresh.astimezone(datetime.timezone.utc).hour,19)
  self.assertEqual(install.astimezone(datetime.timezone.utc).hour,20)
  self.assertEqual((install-refresh).total_seconds(),1800)
 def test_no_security_updates_disabled(self):
  for name in ['apt-daily','apt-daily-upgrade']:
   text=(ROOT/(name+'.conf')).read_text()
   self.assertNotRegex(text,r'(?i)mask|ExecStart|Unattended-Upgrade\s*"0"|Automatic-Reboot')
if __name__=='__main__':unittest.main()
