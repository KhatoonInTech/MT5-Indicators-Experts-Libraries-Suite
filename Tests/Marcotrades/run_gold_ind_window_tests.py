"""Exercise production IND window/candidate methods and real candle-edge policy."""
from pathlib import Path
import re, subprocess, tempfile

root = Path(__file__).resolve().parents[2]
adapter = root / 'Tests/Marcotrades/run_gold_devanci_tests.py'
env = {'__file__': str(adapter)}
exec(compile(adapter.read_text().split('tests=r"""', 1)[0], str(adapter), 'exec'), env)
mock, harness, methods = (env[k] for k in ('mock', 'harness', 'methods'))
mock = re.sub(r'struct SMarcoPivotEntry \{[^\n]*\};\n', '', mock)
mock = re.sub(r'struct SMarcoPivotWatch \{[^\n]*\};\n', '', mock)
mock = re.sub(r'struct CMarcoPivotEntry \{[^\n]*\};\nbool CMarcoPivotEntry::enabled=true;\n', '', mock)
edge = (env['inc'] / 'pivot_entry.mqh').read_text().replace(
    'MqlRates source[], confirmation[];', 'std::vector<MqlRates> source, confirmation;')
rates = r'''
using ENUM_TIMEFRAMES=int;
struct MqlRates {datetime time;double open,high,low,close;};
std::vector<MqlRates> candles;
int iBarShift(string,int tf,datetime t,bool exact){
 for(int i=0;i<(int)candles.size();i++)
  if(exact?candles[i].time==t:candles[i].time<=t&&t<candles[i].time+tf*60)return i;
 return -1;
}
int CopyRates(string,int,int i,int,std::vector<MqlRates>& out){
 if(i<0||i>=(int)candles.size())return 0;out={candles[i]};return 1;
}
'''
mock = mock.replace('struct Wait {', rates + edge + '\nstruct Wait {')
mock = mock.replace('std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh;',
                    'std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh,run_time;std::vector<double>run_low,run_high;')
mock += r'''
bool InpAlwaysWaitIndMitigatingStructure=false; // Existing cases exercise conditional mode.
using SBacktestPivotConfirmation=Confirmation;
struct SRejectionEvent {datetime time,available;string name;datetime until=0;};
struct CTradeRejectionHistory {
 std::vector<SRejectionEvent> events;
 int EventCount(){return events.size();}
 bool EventAt(int i,datetime now,SRejectionEvent& e){e=events[i];return e.available<=now&&(!e.until||now<e.until);}
 static int StructureDirection(string n){
  if(n=="BL-BOS"||n=="BL-CHoCH"||n=="BSL-Swept")return 1;
  if(n=="BR-BOS"||n=="BR-CHoCH"||n=="SSL-Swept")return -1;
  return 0;
 }
};
'''
harness = harness.replace(' CMarcoLBEntryClusters s_clusters;',
                         ' CTradeRejectionHistory m_htfRejection;int EntryFrame(){return m_tradeTF;}\n CMarcoLBEntryClusters s_clusters;')
extra = '\n'.join(env['method'](env['engine'], name) for name in
                  ('IndStructureWindow', 'IndPivotUnbroken', 'IndPivotAttempts'))
extra = extra.replace('datetime &attempts[]', 'std::vector<datetime>& attempts')
extra = extra.replace('double levels[];', 'std::vector<double> levels;')
for obj in ('m_sim', 'zz', 'pv', 'end'):
    extra = re.sub(r'\b' + obj + r'\.', obj + '->', extra)
cluster = (env['inc'] / 'lb_entry_clusters.mqh').read_text().replace(
    'SMarcoLBClusterNode nodes[];', 'std::vector<SMarcoLBClusterNode> nodes;')
tests = r'''
};
int main(){
 CMarcoPivotEntry::Configure(ENTRY_PIVOT_CANDLE_EDGE);
 for(bool buy:{false,true})for(int tf:{1,3,5})for(bool nextBull:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=tf;
  datetime t=6000,step=tf*60,armed=t+step,now=t+4*step;
  h.m_htf_lbs.resize(1);h.m_htf_lb_count=1;auto& z=h.m_htf_lbs[0];
  z.indEntry=true;z.isBullish=buy;z.sourceActive=true;z.entryTriggerTime=t;
  z.indAvailable=armed;z.setupTouchTime=armed;z.m1TouchTime=armed;z.zoneLow=90;z.zoneHigh=110;
  h.m_htfRejection.events={{t,armed,buy?"BR-CHoCH":"BL-CHoCH"},
    {now,now+step,nextBull?"BL-BOS":"BR-BOS"}};
  CHECK(!h.IndStructureWindow(0,armed-1));
  CHECK(h.IndStructureWindow(0,armed));CHECK(z.indMitigatingStructure==t);
  CHECK(h.IndStructureWindow(0,now)); // Future closed structure cannot expire early.
  ZigZag zz;h.zzEntry=&zz;
  Endpoint a{t,buy?80.:120.},b{t+2*step,buy?85.:115.};
  Pivot pa{&a,!buy,"ZZ_1"},pb{&b,!buy,"ZZ_2"};zz.pivots.data={&pa,&pb};
  h.m_m1PivotConfirmations={{t,t+2*step,a.price,!buy},{b.time,now,b.price,!buy}};
  h.m_pivotConfirmations=h.m_m1PivotConfirmations;
  candles={{t,100,buy?98.:120.,buy?80.:102.,100},
           {t+step,100,105,95,100},
           {b.time,100,buy?103.:115.,buy?85.:97.,100},
           {t+3*step,100,105,95,100}};
  sim.run_time={t,t+step,t+2*step,t+3*step,now};
  sim.run_high={120,105,110,110,1000};sim.run_low={80,95,90,90,1};
  std::vector<datetime> attempts;
  CHECK(h.IndPivotAttempts(0,now,&zz,true,attempts)==2);
  CHECK(attempts[0]==t&&attempts[1]==b.time); // Older edge crosses first.
  CHECK(h.IndPivotAttempts(0,now,&zz,false,attempts)==2);
  // An explicit candidate can move backward in time; normal pivot guards remain.
  datetime pivot=0,confirmed=0;double price=0;
  z.indAttemptPivot=b.time;CHECK(h.GetLatestEntryPivot(0,now,&zz,true,pivot,price,confirmed));
  z.indAttemptPivot=t;CHECK(h.GetLatestEntryPivot(0,now,&zz,true,pivot,price,confirmed));CHECK(pivot==t);
  h.allowGuard=false;CHECK(!h.GetLatestEntryPivot(0,now,&zz,true,pivot,price,confirmed));h.allowGuard=true;
  // A prior broken extreme removes only that candidate. Current unknown H/L is ignored.
  if(buy)sim.run_low[2]=79;else sim.run_high[2]=121;
  CHECK(h.IndPivotAttempts(0,now,&zz,true,attempts)==1&&attempts[0]==b.time);
  CHECK(!z.isMitigated&&h.IndStructureWindow(0,now));
  zz.projection=&pb;CHECK(h.IndPivotAttempts(0,now,&zz,true,attempts)==0);zz.projection=nullptr;
  h.m_m1PivotConfirmations[1].availableTime=now+1;
  CHECK(h.IndPivotAttempts(0,now,&zz,true,attempts)==0);
  // Either direction of next structure expires once, at availability, permanently.
  CHECK(!h.IndStructureWindow(0,now+step));CHECK(z.isMitigated&&!z.sourceActive);
  h.m_htfRejection.events.clear();CHECK(!h.IndStructureWindow(0,now+2*step));
 }
 for(bool buy:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  // Historical name must be read at mitigation, even after it becomes a sweep.
  h.m_htfRejection.events={{6000,6060,buy?"BR-CHoCH":"BL-CHoCH",6300},
                          {6000,6300,buy?"BSL-Swept":"SSL-Swept"}};
  CHECK(h.IndStructureWindow(0,6360));CHECK(z.indMitigatingStructure==6000);
  z.indMitigatingStructure=0;h.m_htfRejection.events={{6000,6060,buy?"BL-BOS":"BR-BOS"}};
  CHECK(h.IndStructureWindow(0,6360)); // Mitigating structure may face either direction.
 }

 // Nov 27: BL-IND crossed at 00:45; BR-CHoCH does not exist until 00:49.
 // Both directions: open immediately while mitigation structure forms;
 // expire at the NEXT structure, never at the mitigating structure itself.
 for(bool buy:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  h.m_htfRejection.events={{5300,5360,buy?"BL-BOS":"BR-BOS"},
                          {5500,5560,buy?"BL-BOS":"BR-BOS"},
                          {5700,5760,buy?"BL-BOS":"BR-BOS"},
                          {6180,6240,buy?"BR-CHoCH":"BL-CHoCH"},
                          {6480,6540,buy?"BL-BOS":"BR-BOS"}};
  CHECK(h.IndStructureWindow(0,6060));CHECK(!z.isMitigated&&z.sourceActive);
  CHECK(h.IndStructureWindow(0,6239));CHECK(z.indMitigatingStructure==0);
  CHECK(h.IndStructureWindow(0,6240));CHECK(z.indMitigatingStructure==6180);
  CHECK(h.IndStructureWindow(0,6539));CHECK(!z.isMitigated);
  CHECK(!h.IndStructureWindow(0,6540));CHECK(z.isMitigated);
  z={};z.indEntry=true;z.sourceActive=true;z.isBullish=buy;z.entryTriggerTime=6000;z.indAvailable=6060;
  h.m_htfRejection.events[1].name=buy?"BL-BOS":"BR-BOS";
  CHECK(h.IndStructureWindow(0,6240));CHECK(!z.isMitigated&&z.sourceActive);
 }
 // Three matching predecessors, arbitrary mitigating/next directions and late first call.
 for(bool buy:{false,true})for(int tf:{1,3,15})for(bool mitigatingBull:{false,true})for(bool nextBull:{false,true})for(bool late:{false,true})for(bool previousBull:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=tf;
  datetime step=tf*60,t=6000,armed=t+step,first=t+4*step,second=t+7*step;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=t;z.indAvailable=armed;z.zoneLow=90;z.zoneHigh=110;
  h.m_htfRejection.events={{t-4*step,t-3*step,previousBull?"BL-BOS":"BR-BOS"},
                          {t-3*step,t-2*step,previousBull?"BL-BOS":"BR-BOS"},
                          {t-2*step,t-step,previousBull?"BL-BOS":"BR-BOS"},
                          {first,first+step,mitigatingBull?"BL-BOS":"BR-BOS"},
                          {second,second+step,nextBull?"BL-CHoCH":"BR-CHoCH"}};
  CHECK(!h.IndStructureWindow(0,armed-1));
  if(!late){
   CHECK(h.IndStructureWindow(0,armed)==(previousBull==buy));CHECK(z.indMitigatingStructure==0);
   CHECK(h.IndStructureWindow(0,t+3*step)==(previousBull==buy));
   CHECK(!h.IndPivotReady(0,t-step,buy?80:120,armed,armed)); // Pre-mitigation pivot never reused.
   CHECK(h.IndPivotReady(0,t+step,buy?80:120,t+3*step,t+3*step)); // Can enter before structure confirms.
   CHECK(!h.IndPivotReady(0,t+step,buy?80:120,t+3*step,t+3*step-1)); // No future pivot confirmation.
   sim.run_time={t+3*step};sim.run_low={buy?79.:95.};sim.run_high={buy?105.:121.};
   CHECK(!h.IndPivotUnbroken(buy,t+3*step,buy?80:120,t+4*step));
   CHECK(h.IndStructureWindow(0,first+step));CHECK(z.indMitigatingStructure==first);
   CHECK(h.IndStructureWindow(0,second+step-1));
  }
  CHECK(!h.IndStructureWindow(0,second+step));CHECK(z.isMitigated&&!z.sourceActive);
  h.m_htfRejection.events.clear();CHECK(!h.IndStructureWindow(0,second+2*step));
 }
 // Pre-mitigation direction uses historical names, with sweep structures interrupting the count.
 // Repeated calls and delayed first calls must make the same decision.
 for(bool buy:{false,true})for(bool previousBull:{false,true})for(bool sweep:{false,true})for(bool late:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  string prior=sweep?(previousBull?"BSL-Swept":"SSL-Swept"):(previousBull?"BL-CHoCH":"BR-CHoCH");
  h.m_htfRejection.events={{5700,5760,previousBull?"BR-BOS":"BL-BOS"},
    {5780,5840,prior},{5840,5900,prior},
    {5900,5960,prior,6100},{5900,6100,previousBull?"SSL-Swept":"BSL-Swept"},
    {6200,6260,"BL-BOS"},{6500,6560,"BR-BOS"}};
  if(!late)CHECK(h.IndStructureWindow(0,6060)==(!sweep&&previousBull==buy));
  CHECK(h.IndStructureWindow(0,6120)==(!sweep&&previousBull==buy));
  CHECK(h.IndStructureWindow(0,6259)==(!sweep&&previousBull==buy));
  CHECK(!z.isMitigated&&z.sourceActive);
  CHECK(h.IndStructureWindow(0,6260));CHECK(z.indMitigatingStructure==6200);
  CHECK(!h.IndStructureWindow(0,6560));CHECK(z.isMitigated&&!z.sourceActive);
 }
 // Waiting does not reset the pivot boundary to the mitigating structure.
 // A post-mitigation pivot is retained only if still confirmed and unbroken.
 for(bool buy:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;z.zoneLow=90;z.zoneHigh=110;
  h.m_htfRejection.events={{5900,5960,buy?"BR-BOS":"BL-BOS"},{6240,6300,"BL-BOS"},{6480,6540,"BR-BOS"}};
  CHECK(!h.IndStructureWindow(0,6180));CHECK(!z.isMitigated);
  CHECK(h.IndStructureWindow(0,6300));
  CHECK(h.IndPivotReady(0,6060,buy?80:120,6180,6300));
  sim.run_time={6180,6240};sim.run_low={85,85};sim.run_high={115,115};
  CHECK(h.IndPivotUnbroken(buy,6180,buy?80:120,6300));
  if(buy)sim.run_low[1]=79;else sim.run_high[1]=121;
  CHECK(!h.IndPivotUnbroken(buy,6180,buy?80:120,6300));
  CHECK(!h.IndStructureWindow(0,6540));
 }
 // A delayed rename of a structure from before mitigation is not its completion.
 {
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.entryTriggerTime=6000;z.indAvailable=6060;
  h.m_htfRejection.events={{5900,6120,"BSL-Swept"},{6200,6260,"BL-BOS"}};
  CHECK(!h.IndStructureWindow(0,6120));CHECK(z.indMitigatingStructure==0);
  CHECK(h.IndStructureWindow(0,6260));CHECK(z.indMitigatingStructure==6200);
 }
 // Both modes, both sides, known/unknown preceding direction, and same-bar confirmation.
 for(bool always:{false,true})for(bool buy:{false,true})for(int prior:{-1,0,1})for(bool sameBar:{false,true}){
  InpAlwaysWaitIndMitigatingStructure=always;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  if(prior)h.m_htfRejection.events.push_back({5900,5960,prior==1?"BL-BOS":"BR-BOS"});
  datetime mitigating=sameBar?6000:6240,confirmed=mitigating+60;
  h.m_htfRejection.events.push_back({mitigating,confirmed,buy?"BR-BOS":"BL-BOS"});
  h.m_htfRejection.events.push_back({6480,6540,buy?"BL-BOS":"BR-BOS"});
  CHECK(!h.IndStructureWindow(0,6059));
  if(!sameBar){
   bool early=false; // A single predecessor never bypasses the wait.
   CHECK(h.IndStructureWindow(0,6060)==early);
   CHECK(h.IndStructureWindow(0,confirmed-1)==early);
   CHECK(z.indMitigatingStructure==0&&!z.isMitigated&&z.sourceActive);
  }
  CHECK(h.IndStructureWindow(0,confirmed));CHECK(z.indMitigatingStructure==mitigating);
  CHECK(h.IndStructureWindow(0,6539));
  CHECK(!h.IndStructureWindow(0,6540));CHECK(z.isMitigated&&!z.sourceActive);
 }
 // Nov26: previous BL-CHoCH, mitigation 00:27, BUY attempt 00:32,
 // first mitigating structure at 00:47 known at 00:48.
 for(bool always:{false,true}){
  InpAlwaysWaitIndMitigatingStructure=always;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.isBullish=true;z.sourceActive=true;
  datetime day=1795651200LL;z.entryTriggerTime=day+27*60;z.indAvailable=day+28*60;
  h.m_htfRejection.events={{day-155*60,day-154*60,"BL-CHoCH"},
    {day+47*60,day+48*60,"BR-BOS"},{day+60*60,day+61*60,"BR-BOS"}};
  CHECK(!h.IndStructureWindow(0,day+32*60)); // Only one preceding BL structure.
  CHECK(h.IndStructureWindow(0,day+48*60));
  CHECK(!h.IndStructureWindow(0,day+61*60));
 }
 // Strict consecutive run: insufficient history, 1/2/3/4/5 matching structures,
 // either direction, all structure types, and an interruption at each position.
 for(bool always:{false,true})for(bool buy:{false,true})for(int count=0;count<=5;count++)for(int interrupt=-1;interrupt<count;interrupt++){
  InpAlwaysWaitIndMitigatingStructure=always;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  // Insert in newest-to-oldest order to verify chronology is not array order.
  for(int i=0;i<count;i++){
   bool bull=i==interrupt?!buy:buy;
   string name=i%2==0?(bull?"BL-CHoCH":"BR-CHoCH"):(bull?"BL-BOS":"BR-BOS");
   h.m_htfRejection.events.push_back({5900-i*100,5960-i*100,name});
  }
  // Non-structure labels and not-yet-known structures must not affect the run.
  h.m_htfRejection.events.push_back({5950,5990,"annotation"});
  h.m_htfRejection.events.push_back({5980,6120,buy?"BR-BOS":"BL-BOS"});
  h.m_htfRejection.events.push_back({6240,6300,buy?"BR-BOS":"BL-BOS"});
  h.m_htfRejection.events.push_back({6480,6540,buy?"BL-BOS":"BR-BOS"});
  bool early=!always&&count>=3&&(interrupt<0||interrupt>=3);
  CHECK(h.IndStructureWindow(0,6060)==early);
  CHECK(h.IndStructureWindow(0,6299)==early); // Later history cannot alter the pre-mitigation run.
  CHECK(z.indMitigatingStructure==0&&!z.isMitigated);
  CHECK(h.IndStructureWindow(0,6300));CHECK(z.indMitigatingStructure==6240);
  CHECK(!h.IndStructureWindow(0,6540));CHECK(z.isMitigated&&!z.sourceActive);
 }
 // Either sweep at any of the last three positions interrupts this count.
 // A sweep farther back is harmless once three ordinary structures follow it.
 // Read the label at mitigation, ignoring a later rename in either direction.
 for(bool buy:{false,true})for(bool sweepBull:{false,true})for(int position=0;position<4;position++)for(int renamed=0;renamed<3;renamed++){
  InpAlwaysWaitIndMitigatingStructure=false;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.sourceActive=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  string normal=buy?"BL-BOS":"BR-BOS",sweep=sweepBull?"BSL-Swept":"SSL-Swept";
  for(int i=0;i<4;i++){
   datetime t=5900-i*100;
   if(i!=position)h.m_htfRejection.events.push_back({t,t+60,normal});
   else if(renamed==0)h.m_htfRejection.events.push_back({t,t+60,sweep});
   else{
    h.m_htfRejection.events.push_back({t,t+60,renamed==1?normal:sweep,6100});
    h.m_htfRejection.events.push_back({t,6100,renamed==1?sweep:normal});
   }
  }
  h.m_htfRejection.events.push_back({6240,6300,normal});
  h.m_htfRejection.events.push_back({6480,6540,normal});
  bool early=position>=3||renamed==1;
  CHECK(h.IndStructureWindow(0,6060)==early);
  CHECK(h.IndStructureWindow(0,6200)==early);
  CHECK(h.IndStructureWindow(0,6300));
  CHECK(!h.IndStructureWindow(0,6540));
 }
 // Two records for the same structure cannot count as two structures.
 for(bool buy:{false,true}){
  InpAlwaysWaitIndMitigatingStructure=false;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  h.m_htf_lbs.resize(1);auto& z=h.m_htf_lbs[0];z.indEntry=true;z.isBullish=buy;
  z.entryTriggerTime=6000;z.indAvailable=6060;
  string name=buy?"BL-BOS":"BR-BOS";
  h.m_htfRejection.events={{5900,5960,name},{5900,5960,name},{5800,5860,name}};
  CHECK(!h.IndStructureWindow(0,6060));
 }
 InpAlwaysWaitIndMitigatingStructure=false;
 // Actual screenshot candles: the 20:07 SELL pivot is valid at 20:09, but
 // its low is never crossed before the 20:13 high break / next structure.
 candles={{6000,3554.815,3565.428,3554.074,3562.333},
          {6060,3562.204,3563.037,3558.976,3560.818}};
 SMarcoPivotEntry edge{};CHECK(CMarcoPivotEntry::Prepare(edge,"X",1,false,6000,6120,6120));
 CHECK(edge.level==3554.074&&!edge.nextOpen);
 for(auto c:std::vector<MqlRates>{{6120,3560.706,3561.857,3559.348,3561.686},
      {6180,3561.735,3562.606,3558.718,3560.971},{6240,3560.853,3562.279,3558.834,3559.398}}){
  double fill,hi,lo;bool intra;CHECK(!CMarcoPivotEntry::Bar(edge,false,c.open,c.high,c.low,c.close,fill,intra,hi,lo));
 }
 std::cout<<checks<<" Gold structure-window / all-pivot checks passed\n";
}
'''
assert 'CMarcoPivotEntry::Configure(ENTRY_PIVOT_CANDLE_EDGE);' in env['new']
scan = env['engine'][env['engine'].index('// 3. SCAN NEW ENTRY TRIGGERS'):]
assert scan.index('IndStructureWindow(k,') < scan.index('SkipEntryTFIndLink(k,')
assert 'for(int attempt=0;attempt<ArraySize(attempts);attempt++)' in scan
assert 'if(anyPivot) m_htf_lbs[k].pivotEntry.nextOpen=false;' in scan
with tempfile.TemporaryDirectory(prefix='gold_ind_window_test_') as folder:
    cpp, exe = Path(folder)/'test.cpp', Path(folder)/'test.exe'
    cpp.write_text(mock + env['policy'] + cluster + harness + methods + extra + tests)
    subprocess.run(['C:/MinGW/bin/g++.exe', '-std=c++17', str(cpp), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
