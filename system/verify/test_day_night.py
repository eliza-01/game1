"""Verify midnight splits, gaps, boundaries and atomic editor saves."""
import copy, json, shutil, tempfile, unittest, sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"system/control-center"))
from mechanics import day_night

class DayNightTest(unittest.TestCase):
    def settings(self,periods):
        return dict(schemaVersion=1,enabled=True,fallbackDaySeconds=3600,periods=periods,transitionSeconds=0,visualUpdateHz=20)
    def row(self,a,b,d):
        return dict(startMinute=a,endMinute=b,durationSeconds=d)
    def test_midnight_and_gaps(self):
        plan=day_night.compile_schedule(self.settings([self.row(1320,120,600),self.row(360,960,1800)]))
        rows=plan["segments"]
        self.assertEqual([(r["startMinute"],r["endMinute"],r["seconds"]) for r in rows],[(0,120,300),(120,360,600),(360,960,1800),(960,1320,900),(1320,1440,300)])
        self.assertEqual(3900,plan["cycleSeconds"])
        self.assertEqual(0,rows[0]["startSeconds"])
        self.assertEqual(3900,rows[-1]["endSeconds"])
        self.assertTrue(all(a["endSeconds"]==b["startSeconds"] for a,b in zip(rows,rows[1:])))
    def test_boundaries(self):
        self.assertEqual(3600,day_night.compile_schedule(self.settings([]))["cycleSeconds"])
        self.assertEqual(120,day_night.compile_schedule(self.settings([self.row(0,1440,120)]))["cycleSeconds"])
        self.assertEqual(660,day_night.compile_schedule(self.settings([self.row(0,720,60),self.row(720,0,600)]))["cycleSeconds"])
        self.assertFalse(day_night.compile_schedule(dict(self.settings([]),enabled=False))["enabled"])
    def test_invalid(self):
        for rows in ([self.row(1320,120,600),self.row(60,300,60)],[self.row(0,120,60),self.row(119,360,60)],[self.row(60,60,60)],[self.row(-1,60,60)],[self.row(0,60,5)]):
            with self.assertRaises(ValueError):day_night.compile_schedule(self.settings(rows))
    def test_smoothing_preserves_periods(self):
        data=dict(self.settings([self.row(0,360,240),self.row(360,1080,120),self.row(1080,1440,240)]),transitionSeconds=5)
        plan=day_night.compile_schedule(data)
        self.assertEqual(600,plan["cycleSeconds"])
        rows=plan["segments"]
        self.assertEqual([240,120,240],[r["seconds"] for r in rows])
        for i,r in enumerate(rows):
            w=r["rampSeconds"];a,b,c=r["startRate"],r["midRate"],r["endRate"]
            self.assertAlmostEqual(r["endMinute"]-r["startMinute"],.5*w*(a+b)+(r["seconds"]-2*w)*b+.5*w*(b+c))
            self.assertAlmostEqual(c,rows[(i+1)%len(rows)]["startRate"])
            self.assertGreater(min(a,b,c),0)
        extreme=dict(self.settings([self.row(0,1,86400),self.row(1,1440,6)]),transitionSeconds=60)
        for r in day_night.compile_schedule(extreme)["segments"]:
            self.assertGreater(r["midRate"],0)
            self.assertLessEqual(r["rampSeconds"],r["seconds"]*.25)
    def test_save_cas(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            for path in [day_night.SOURCE,day_night.OUTPUT]:
                (root/path).parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(ROOT/path,root/path)
            previous=day_night.load(root)
            next=self.settings([self.row(60,300,180),self.row(360,960,900)])
            snap=day_night.save(next,previous,root)
            self.assertEqual(next,snap["settings"])
            day_night.verify(root)
            with self.assertRaisesRegex(ValueError,"changed elsewhere"):day_night.save(previous,previous,root)
            with self.assertRaises(ValueError):day_night.save(self.settings([self.row(0,60,2)]),next,root)
            self.assertEqual(next,day_night.load(root));day_night.verify(root)

if __name__=="__main__":unittest.main()
