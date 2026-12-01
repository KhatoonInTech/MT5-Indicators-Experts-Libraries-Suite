"""Execute Gold's counter-run guard against versioned production structure history."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
adapter = root / 'Tests/Marcotrades/run_gold_sweep_link_tests.py'
env = {'__file__': str(adapter)}
exec(compile(adapter.read_text().split("support = r'''", 1)[0], str(adapter), 'exec'), env)
context = env['env']
cases = r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
int main(){
 for(int tf:{1,3,5,15})for(int d:{-1,1})for(int count:{1,2,4,7})for(int mode=0;mode<8;mode++){
  CMarcoM1LBContext c(tf);auto &history=c.rejectionHistory;
  datetime step=PeriodSeconds(tf),t=step,linked=0;
  string oppositeSweep=d==1?"SSL-Swept":"BSL-Swept";
  string oppositeBos=d==1?"BR-BOS":"BL-BOS";
  string supporting=d==1?"BL-CHoCH":"BR-CHoCH";
  // Mode 1 has no sweep origin. Mode 2 adds a bracketed counter structure.
  history.Observe(mode==1?oppositeBos:oppositeSweep,t,t+step,t-1,100);
  for(int j=0;j<count;j++){t+=step;history.Observe(oppositeBos,t,t+step,t-1,100);}
  if(mode==2){t+=step;history.Observe(supporting,t,t+step,t-1,100);t+=step;history.Observe(oppositeBos,t,t+step,t-1,100);}
  // Mode 3 has two supporting structures; mode 4 has none.
  if(mode==3){t+=step;history.Observe(supporting,t,t+step,t-1,100);}
  if(mode!=4){t+=step;history.Observe(supporting,t,t+step,t-1,100);}
  t+=step;SGoldSweepSignal signal{};signal.time=t;signal.available=t+2*step;signal.direction=d;
  history.Observe(d==1?"BSL-Swept":"SSL-Swept",t,signal.available,t-1,100);
  history.Observe(d==1?"BL-BOS":"BR-BOS",t+step,signal.available,t,100);
  // Future reclassification must not rewrite the chain at sweep discovery.
  if(mode==5)history.Observe(supporting,2*step,signal.available+step,step,100);
  // A sweep origin first recognized after entry must not block retroactively.
  if(mode==6){history.Reset();history.Observe(oppositeBos,step,2*step,1,100);
   history.Observe(oppositeBos,2*step,3*step,1,100);history.Observe(supporting,3*step,4*step,1,100);
   signal.time=4*step;signal.available=6*step;
   history.Observe(oppositeSweep,step,7*step,1,100);}
  datetime now=signal.available+(mode==5||mode==6?step:0);
  if(mode==7)now=signal.available-1;
  bool expected=mode==0||mode==2||mode==3||mode==5;
  if(c.GoldSweepCounterRun(signal,now,linked)!=expected)std::cerr<<"tf="<<tf<<" d="<<d<<" count="<<count<<" mode="<<mode<<" expected="<<expected<<"\n";
  CHECK(c.GoldSweepCounterRun(signal,now,linked)==expected);
  if(expected)CHECK(linked==step);
 }

 // A lone counter can be source-adjacent or trailing. Two need both
 // brackets. Test repeated gaps, both sides and history timing.
 for(int tf:{1,3,5,15})for(int d:{-1,1})for(int gap=0;gap<=3;gap++)for(int mode=0;mode<5;mode++){
  CMarcoM1LBContext c(tf);datetime step=PeriodSeconds(tf),t=step,linked=0;
  string sweep=d==1?"SSL-Swept":"BSL-Swept";
  string bos=d==1?"BR-BOS":"BL-BOS",counter=d==1?"BL-CHoCH":"BR-CHoCH";
  auto add=[&](string name){c.ms->all_event_names.Add(name);c.ms->all_event_times.Add(t);
   c.rejectionHistory.Observe(name,t,t+step,t-1,100);t+=step;};
  add(sweep);
  if(mode!=1)add(bos); // Counter run must have a regular matching left bracket.
  for(int j=0;j<gap;j++)add(counter);
  if(mode!=2)add(bos); // Counter run must have a matching right bracket.
  if(mode==3){for(int j=0;j<gap;j++)add(counter);add(bos);}
  if(mode==4){add(d==1?"BSL-Swept":"SSL-Swept");add(bos);} // Other sweep is a boundary.
  bool expected=gap<=2 && mode!=4 && (gap<=1 || (mode!=1&&mode!=2));
  CHECK(c.SweepContinuation(d==1,t-step)==(expected?step:0));
  add(counter); // Existing immediate pre-sweep supporting structure exception.
  SGoldSweepSignal signal{};signal.time=t;signal.available=t+2*step;signal.direction=d;
  CHECK(c.GoldSweepCounterRun(signal,signal.available,linked)==expected);
  if(expected)CHECK(linked==step);
 }
 // A future right bracket cannot make an unfinished gap block retroactively.
 for(int d:{-1,1}){
  CMarcoM1LBContext c(1);auto &h=c.rejectionHistory;
  string sweep=d==1?"SSL-Swept":"BSL-Swept",bos=d==1?"BR-BOS":"BL-BOS",counter=d==1?"BL-CHoCH":"BR-CHoCH";
  h.Observe(sweep,60,120,1,100);h.Observe(bos,120,180,1,100);
  h.Observe(counter,180,240,1,100);h.Observe(counter,210,270,1,100);
  h.Observe(bos,240,600,1,100);h.Observe(counter,300,360,1,100);
  SGoldSweepSignal signal{};signal.time=360;signal.available=480;signal.direction=d;datetime linked=0;
  CHECK(!c.GoldSweepCounterRun(signal,600,linked));
 }

 // Exit drawdown references the first opposing structure's frozen protected
 // pivot, never an unconfirmed or later relabelled structure.
 for(int d:{-1,1}){
  CMarcoM1LBContext c(1);auto &h=c.rejectionHistory;
  string name=d==1?"BL-BOS":"BR-BOS";
  h.Observe(name,200,260,190,d==1?90:130);
  CHECK(c.GoldStructureProtectedPrice(200,259,d)==0);
  CHECK(c.GoldStructureProtectedPrice(200,260,d)==(d==1?90:130));
  CHECK(c.GoldStructureProtectedPrice(200,260,-d)==0);
  h.Observe(d==1?"BSL-Swept":"SSL-Swept",200,400,195,500);
  CHECK(c.GoldStructureProtectedPrice(200,260,d)==(d==1?90:130));
  CHECK(c.GoldStructureProtectedPrice(200,400,d)==0);
 }

 // Three matching structures before the last two pre-sweep structures.
 // Freeze at discovery, mirror both sides, and never count a sweep as BOS/CHoCH.
 for(int tf:{1,3,5,15})for(int d:{-1,1})for(int run:{0,1,2,3,4,7})for(int mode=0;mode<7;mode++){
  CMarcoM1LBContext c(tf);auto &h=c.rejectionHistory;datetime step=PeriodSeconds(tf),t=step;
  string same=d==1?"BL-BOS":"BR-BOS",other=d==1?"BR-CHoCH":"BL-CHoCH",sw=d==1?"BSL-Swept":"SSL-Swept";
  for(int j=0;j<run;j++){
   string name=(mode==2&&j==run-2)?other:(mode==3&&j==run-1)?sw:same;
   h.Observe(name,t,t+step,1,100);t+=step;
  }
  h.Observe(mode==0?other:same,t,t+step,1,100);t+=step;
  h.Observe(mode==4?other:same,t,t+step,1,100);t+=step;
  SGoldSweepSignal s{};s.time=t;s.available=t+2*step;s.direction=d;
  h.Observe(sw,t,s.available,1,100);h.Observe(same,t+step,s.available,t,100);
  if(mode==5&&run>0)h.Observe(other,run*step,s.available+step,1,100); // Future rewrite ignored.
  if(mode==6&&run>0){h.Reset(); // Required history becomes visible too late.
   for(int j=0;j<run;j++)h.Observe(same,(j+1)*step,s.available+step,1,100);
   h.Observe(same,(run+1)*step,s.available,1,100);h.Observe(same,(run+2)*step,s.available,1,100);
   h.Observe(sw,t,s.available,1,100);h.Observe(same,t+step,s.available,t,100);
  }
  bool expected=(run>=3&&(mode==0||mode==1||mode==5)) || (mode==2&&run>=4);
  CHECK(c.GoldSweepSingleStructure(s)==expected);
  SGoldSweepSignal discovered{};CHECK(c.GoldSweepAtClose(s.available,discovered));
  CHECK(discovered.singleStructure==expected);CHECK(discovered.pivotTime==t);CHECK(discovered.pivotPrice==100);
 }

 // A bracketed one/two-event counter run preserves the matching count.
 // Three counters, incomplete brackets, sweeps and future data cannot bridge.
 for(int tf:{1,3,5,15})for(int d:{-1,1})for(int gap=0;gap<=3;gap++)for(int mode=0;mode<7;mode++){
  CMarcoM1LBContext c(tf);auto &h=c.rejectionHistory;datetime step=PeriodSeconds(tf),t=step;
  string same=d==1?"BL-BOS":"BR-BOS",other=d==1?"BR-CHoCH":"BL-CHoCH",sw=d==1?"BSL-Swept":"SSL-Swept";
  auto add=[&](string name){h.Observe(name,t,t+step,1,100);t+=step;};
  if(mode!=1){add(same);add(same);} // Two older matching structures.
  datetime gapAt=t;
  for(int j=0;j<gap;j++)add(other);
  if(mode==4)add(sw); // A sweep interrupts the run.
  datetime bracket=t;
  if(mode!=2)add(same); // Most recent matching bracket, before exclusions.
  if(mode==3){for(int j=0;j<gap;j++)add(other);add(same);} // Repeated bridged gaps.
  add(other);add(same); // Exactly two excluded structures.
  SGoldSweepSignal s{};s.time=t;s.available=t+2*step;s.direction=d;
  h.Observe(sw,t,s.available,1,100);h.Observe(same,t+step,s.available,t,100);
  if(mode==5)h.Observe(other,bracket,s.available+step,1,100); // Later changes ignored.
  if(mode==6&&gap>0)h.Observe(same,gapAt,s.available+step,1,100); // Future repair ignored.
  bool expected=gap<=2 && mode!=1 && mode!=2 && mode!=4;
  CHECK(c.GoldSweepSingleStructure(s)==expected);
  SGoldSweepSignal discovered{};CHECK(c.GoldSweepAtClose(s.available,discovered));
  CHECK(discovered.singleStructure==expected);
 }


 // The shortcut ignores the last two pre-sweep structures as before.
 // Immediately before that cutoff, one unbracketed counter is tolerated;
 // two fail even when three older matching structures exist.
 for(int tf:{1,3,15})for(int d:{-1,1})for(int gap=0;gap<=3;gap++){
  CMarcoM1LBContext c(tf);auto &h=c.rejectionHistory;datetime step=PeriodSeconds(tf),t=step;
  string same=d==1?"BL-BOS":"BR-BOS",other=d==1?"BR-CHoCH":"BL-CHoCH";
  auto add=[&](string name){h.Observe(name,t,t+step,1,100);t+=step;};
  add(same);add(same);add(same);
  for(int j=0;j<gap;j++)add(other);
  add(other);add(same); // Existing two excluded structures.
  SGoldSweepSignal sig{};sig.time=t;sig.available=t+2*step;sig.direction=d;
  CHECK(c.GoldSweepSingleStructure(sig)==(gap<=1));
 }
 // Sweep source pivots inside an IND active when the pivot candle completed
 // cannot veto opposite entries. Later zone/state/bounds changes do not rewrite it.
 for(int tf:{1,3,15})for(int d:{-1,1})for(int pool:{0,1})for(int mode=0;mode<13;mode++){
  CMarcoM1LBContext c(tf);auto &h=c.rejectionHistory;datetime step=PeriodSeconds(tf),linked=0;
  string sw=d==1?"BSL-Swept":"SSL-Swept",bos=d==1?"BL-BOS":"BR-BOS",other=d==1?"BR-CHoCH":"BL-CHoCH";
  auto z=new CInducementZone();z->id="source-ind";z->isBullish=mode==1 ? d!=1 : d==1;
  z->isInducement=mode!=2;z->isMitigated=mode==3;z->zoneLow=90;z->zoneHigh=110;
  if(mode==4){z->zoneLow=120;z->zoneHigh=130;} // Later expansion must not apply earlier.
  if(pool==0)c.goldGuardInd.m_zones.Add(z);else c.ind->m_zones.Add(z);
  c.CaptureGoldSweepIndZones(mode==5 ? 5*step : step); // Pivot completes at 4*step.
  if(mode==6||mode==7){z->isMitigated=true;c.CaptureGoldSweepIndZones((mode==6?3:4)*step);}
  if(mode==8){z->isMitigated=true;c.CaptureGoldSweepIndZones(5*step);} // Mitigated after formation.
  if(mode==4){z->zoneLow=90;c.CaptureGoldSweepIndZones(5*step);}
  if(mode==9){z->zoneLow=120;z->zoneHigh=130;c.CaptureGoldSweepIndZones(5*step);}
  double pivot=mode==10?90:mode==11?110:100; // Inclusive bounds.
  h.Observe(sw,2*step,6*step,step,500); // Old CHoCH pivot is deliberately wrong.
  h.Observe(bos,5*step,6*step,mode==12?0:3*step,pivot);
  c.ms->all_event_names.Add(sw);c.ms->all_event_times.Add(2*step);
  c.ms->all_event_names.Add(bos);c.ms->all_event_times.Add(5*step);
  bool exempt=mode==0||mode==8||mode==9||mode==10||mode==11;
  CHECK(c.GoldSweepPivotFormedInsideInd(2*step,d,6*step)==exempt);
  CHECK(!c.GoldSweepPivotFormedInsideInd(2*step,d,6*step-1));
  CHECK(c.SweepContinuation(d==-1,5*step)==(exempt?0:2*step));
  h.Observe(other,6*step,7*step,5*step,100);
  SGoldSweepSignal signal{};signal.time=7*step;signal.available=9*step;signal.direction=-d;
  CHECK(c.GoldSweepCounterRun(signal,signal.available,linked)==!exempt);
  CHECK(linked==(exempt?0:2*step));
 }
 // Source identity must be a sweep BEFORE the conversion, and the successor
 // must be adjacent. A same-close unrelated CHoCH rename is insufficient.
 for(int d:{-1,1})for(int mode=0;mode<5;mode++){
  CMarcoM1LBContext c(1);auto &h=c.rejectionHistory;
  h.Observe(mode==1?"BL-BOS":(d==1?"BSL-Swept":"SSL-Swept"),100,160,90,100);
  if(mode==2)h.Observe("BR-BOS",150,210,140,100);
  h.Observe(d==1?"BL-CHoCH":"BR-CHoCH",200,260,190,100);
  SGoldSweepSignal s{};s.time=mode==3?100:200;s.available=320;s.direction=-d;
  if(mode==4)s.direction=d;
  h.Observe(d==1?"BR-CHoCH":"BL-CHoCH",100,320,90,100);
  h.Observe(d==1?"SSL-Swept":"BSL-Swept",s.time,320,190,100);
  CHECK(c.GoldSweepReplaces(100,d,s)==(mode==0||mode==3));
 }
 std::cout<<checks<<" Gold counter-run / conversion identity checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_counter_run_') as folder:
    cpp, exe = Path(folder) / 'test.cpp', Path(folder) / 'test.exe'
    cpp.write_text(context['mock'] + context['source'] + cases)
    subprocess.run(['C:/MinGW/bin/g++.exe', '-std=c++17', '-O0', '-fmax-errors=3', str(cpp), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
