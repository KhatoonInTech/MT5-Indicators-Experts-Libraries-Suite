"""Gold sweep veto with production sweep renaming, frozen history and candidate retirement."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
adapter = root / 'Tests/Marcotrades/replay_us30_context.py'
engine = (root / 'Include/Custom/Marcotrades/gold_deVanci_backtest.mqh').read_text()
prefix = adapter.read_text().split("main = r'''", 1)[0]
prefix = prefix.replace("'marco_live_auto' if '--live-context' in sys.argv else 'marco_backtest'", "'gold_deVanci_backtest'")
prefix = prefix.replace("sources.append(back[", "sources.append((ROOT/'Include/Custom/Marcotrades/gold_deVanci_entry.mqh').read_text())\nsources.append((ROOT/'Include/Custom/Marcotrades/gold_deVanci_exits.mqh').read_text())\nsources.append(back[")
prefix = prefix.replace("'Marcotrades/Inducements.mqh'", "'Marcotrades/gold_deVanci_ind_distances.mqh', 'Marcotrades/gold_deVanci_inducements.mqh'")
env = {'__file__': str(adapter)}
exec(compile(prefix, str(adapter), 'exec'), env)
env['source']=env['source'].replace('SweepBeyondActiveInd(signal,now,frame,ind)', 'SweepBeyondActiveInd(signal,now,frame,*ind)')
env['source']=env['source'].replace('SweepNearSameInd(signal,now,frame,ind,', 'SweepNearSameInd(signal,now,frame,*ind,')
env['source']=env['source'].replace('frame,rejectionHistory,ind,', 'frame,rejectionHistory,*ind,')
env['source']=env['source'].replace('ActiveIndDirections(buy,entry,now,frame,ind,', 'ActiveIndDirections(buy,entry,now,frame,*ind,')

env['source']=env['source'].replace('ConversionActiveInd(buy,entry,pivot,now,frame,ind,', 'ConversionActiveInd(buy,entry,pivot,now,frame,*ind,')
env['source']=env['source'].replace('EntryEnclosedByActiveInd(buy,entry,now,frame,ind,', 'EntryEnclosedByActiveInd(buy,entry,now,frame,*ind,')

env['mock'] += r'''
struct MqlDateTime {int year,mon,day,hour,min,sec;};
bool TimeToStruct(datetime t,MqlDateTime &out){time_t stamp=t;auto v=*gmtime(&stamp);out={v.tm_year+1900,v.tm_mon+1,v.tm_mday,v.tm_hour,v.tm_min,v.tm_sec};return true;}
datetime StructToTime(MqlDateTime v){std::tm t{};t.tm_year=v.year-1900;t.tm_mon=v.mon-1;t.tm_mday=v.day;t.tm_hour=v.hour;t.tm_min=v.min;t.tm_sec=v.sec;return std::mktime(&t);}
'''

def method(name):
    match = re.search(r'^   \w+\s+' + name + r'\(', engine, re.M)
    a = engine.index('{', match.end())
    b, depth = a + 1, 1
    while depth:
        depth += (engine[b] == '{') - (engine[b] == '}')
        b += 1
    return engine[match.start():b].replace('m1LBContext.', 'm1LBContext->')

# Execute the capture statements from the real Update method, not a parallel policy.
capture = engine[engine.index('      ArrayResize(goldBuySweepLinks'):engine.index('      rejectionHistory.BeginZones()')]
support = r'''
class TestContext: public CMarcoM1LBContext {
public:
 TestContext(int tf):CMarcoM1LBContext(tf){}
 int priorEvents=0;
 void Capture(datetime barTime,double high=130,double low=70){
  int i=times.size();times.push_back(barTime);highs.push_back(high);lows.push_back(low);closes.push_back(100);
  CaptureGoldStructure(i,priorEvents);priorEvents=ms->all_event_names.Total();
''' + capture + r'''
 }
};
struct Cached {
 bool indEntry=true,isBullish=false,sourceActive=true,isMitigated=false;int touchCount=0;
 datetime entryTriggerTime=0,indAvailable=0,mitigationTime=0;
 double zoneLow=80,zoneHigh=120;string id="setup";
};
class Candidate {
public:
 int m_tradeTF=3,selected=1;string m_symbol="X";TestContext* m1LBContext=nullptr;
 std::vector<Cached> m_htf_lbs;
 int EntryFrame(){return selected;}
''' + method('SkipEntryTFSweepLink') + r'''
};
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void add(TestContext& c,datetime t,string name){c.ms->AddEvent(t,name,t-1,t,100);c.ms->ProcessRenamingRules();}
int main(){
 for(int tf:{1,2,3,5,60})for(bool buy:{false,true}){
  datetime s=PeriodSeconds(tf),linked=0;
  string bos=buy?"BR-BOS":"BL-BOS",choch=buy?"BR-CHoCH":"BL-CHoCH";
  string other=buy?"BL-CHoCH":"BR-CHoCH",sweep=buy?"SSL-Swept":"BSL-Swept";
  TestContext c(tf);
  add(c,s,bos);add(c,2*s,other);c.Capture(2*s);
  CHECK(c.SweepContinuation(buy,2*s)==0); // Sweep not yet confirmed.
  CHECK(!c.LinkedSweepMitigation(buy,2*s,3*s,80,120,3*s,linked));
  add(c,3*s,choch);c.Capture(3*s);
  datetime eventTime=0;int eventDirection=0;double eventPrice=0;
  CHECK(c.GoldStructureAtClose(4*s,eventTime,eventDirection,eventPrice));
  CHECK(eventTime==3*s&&eventDirection==(buy?-1:1)&&eventPrice==100);
  CHECK(!c.GoldStructureAtClose(4*s-1,eventTime,eventDirection,eventPrice));
  CHECK(!c.GoldStructureAtClose(4*s+1,eventTime,eventDirection,eventPrice));
  CHECK(c.ms->all_event_names.At(1)==sweep); // Actual shared engine rename.
  CHECK(c.SweepContinuation(buy,3*s)==2*s);
  CHECK(c.LinkedSweepMitigation(buy,3*s,4*s,80,120,4*s,linked));CHECK(linked==2*s);
  CHECK(!c.LinkedSweepMitigation(buy,2*s,3*s,80,120,4*s,linked)); // No backdated veto.
  CHECK(!c.LinkedSweepMitigation(buy,2*s,5*s,80,120,5*s,linked)); // First crossing wins.
  add(c,4*s,bos);c.Capture(4*s);
  CHECK(!c.LinkedSweepMitigation(buy,4*s,7*s,80,120,5*s-1,linked)); // Incomplete bar.
  CHECK(c.LinkedSweepMitigation(buy,4*s,7*s,80,120,5*s,linked));CHECK(linked==2*s);
  // Applies to all setup timeframes, including the selected entry timeframe itself.
  for(int setup:{1,2,3,4,5,60}){
   Candidate candidate;candidate.m_tradeTF=setup;candidate.selected=tf;candidate.m1LBContext=&c;
   Cached state;state.isBullish=buy;state.entryTriggerTime=4*s;state.indAvailable=7*s;
   candidate.m_htf_lbs={state};CHECK(candidate.SkipEntryTFSweepLink(0,5*s));
   auto &result=candidate.m_htf_lbs[0];
   CHECK(!result.sourceActive&&result.isMitigated&&result.touchCount>0);CHECK(result.mitigationTime==5*s);
   CHECK(CTradeRejection::Used(result.touchCount,result.isMitigated));
   candidate.m_htf_lbs={state};candidate.m_htf_lbs[0].indEntry=false;
   CHECK(!candidate.SkipEntryTFSweepLink(0,5*s));CHECK(candidate.m_htf_lbs[0].sourceActive);
   candidate.m_htf_lbs={state};candidate.m1LBContext=nullptr;CHECK(!candidate.SkipEntryTFSweepLink(0,5*s));
  }
  // One trailing counter preserves the sequence. Earlier mitigation
  // snapshots remain frozen, including across later sweep relabelling.
  add(c,5*s,other);c.Capture(5*s);
  CHECK(c.SweepContinuation(buy,5*s)==2*s);
  CHECK(c.LinkedSweepMitigation(buy,5*s,6*s,80,120,6*s,linked));
  CHECK(c.LinkedSweepMitigation(buy,4*s,7*s,80,120,6*s,linked));CHECK(linked==2*s);
  // Boundary touches do not count; a later actual crossing does.
  TestContext touch(tf);add(touch,s,bos);add(touch,2*s,other);add(touch,3*s,choch);
  touch.Capture(3*s,120,80);touch.Capture(4*s);
  CHECK(!touch.LinkedSweepMitigation(buy,3*s,4*s,80,120,5*s,linked));
  CHECK(touch.LinkedSweepMitigation(buy,3*s,5*s,80,120,5*s,linked));CHECK(linked==2*s);
  CHECK(!touch.LinkedSweepMitigation(buy,5*s,6*s,80,120,6*s,linked));
  // Sweeps need at least one following same-direction BOS/CHoCH and the correct side.
  TestContext single(tf);add(single,s,sweep);single.Capture(s);
  CHECK(!single.LinkedSweepMitigation(buy,s,2*s,80,120,2*s,linked));
  add(single,2*s,bos);single.Capture(2*s);
  CHECK(single.LinkedSweepMitigation(buy,2*s,3*s,80,120,3*s,linked));
  CHECK(!single.LinkedSweepMitigation(!buy,2*s,3*s,80,120,3*s,linked));
  // Renaming can explicitly remove the old sweep from the market-structure
  // registry; the already captured setup decision must still retain it.
  TestContext renamed(tf);add(renamed,s,sweep);add(renamed,2*s,choch);renamed.Capture(2*s);
  CHECK(renamed.LinkedSweepMitigation(buy,2*s,3*s,80,120,3*s,linked));
  add(renamed,3*s,other);renamed.Capture(3*s);
  CHECK(renamed.ms->all_event_names.At(0)==other);
  CHECK(!renamed.LinkedSweepMitigation(buy,3*s,4*s,80,120,4*s,linked));
  CHECK(renamed.LinkedSweepMitigation(buy,2*s,4*s,80,120,4*s,linked));CHECK(linked==s);
  CHECK(renamed.GoldStructureAtClose(3*s,eventTime,eventDirection,eventPrice));
  CHECK(eventDirection==(buy?-1:1)&&eventTime==2*s); // Later rename cannot change the old direction.
  renamed.Capture(4*s);CHECK(!renamed.GoldStructureAtClose(5*s,eventTime,eventDirection,eventPrice)); // No new event.
  // Arbitrarily many continuation structures preserve the causal sequence.
  for(int n=3;n<=25;n++){add(single,n*s,bos);single.Capture(n*s);CHECK(single.SweepContinuation(buy,n*s)==s);}
  // One trailing counter is allowed; a second unbracketed counter ends the chain.
  single.ms->all_event_names.Add(other);single.ms->all_event_times.Add(26*s);
  single.Capture(26*s);CHECK(single.LinkedSweepMitigation(buy,26*s,27*s,80,120,27*s,linked));
  single.ms->all_event_names.Add(other);single.ms->all_event_times.Add(27*s);
  single.Capture(27*s);CHECK(!single.LinkedSweepMitigation(buy,27*s,28*s,80,120,28*s,linked));
 }
 // Reversal continuity spans the whole lifetime from the first open position,
 // on the selected entry timeframe, and freezes history at physical mitigation.
 for(int tf:{1,2,3,5,60})for(bool buy:{false,true}){
  datetime s=PeriodSeconds(tf),at=0;int count=0;
  string support=buy?"BR-BOS":"BL-BOS",opposite=buy?"BL-CHoCH":"BR-CHoCH";
  TestContext c(tf);
  c.rejectionHistory.Observe(opposite,s,2*s,s-1,100,100); // Before opening.
  c.rejectionHistory.Observe(support,2*s,3*s,2*s-1,100,100);
  c.rejectionHistory.Observe(support,3*s,4*s,3*s-1,100,100);
  c.Capture(4*s,120,80);c.Capture(5*s);
  CHECK(!c.GoldReversalMitigation(buy,2*s,4*s,6*s,80,120,6*s-1,at,count));
  CHECK(c.GoldReversalMitigation(buy,2*s,4*s,6*s,80,120,6*s,at,count));
  CHECK(at==5*s&&count==2); // Strict boundary touch ignored; first crossing wins.
  CHECK(c.GoldReversalMitigation(buy,s,4*s,6*s,80,120,6*s,at,count));CHECK(count==-1);
  // Later relabelling of an old event cannot rewrite the historical decision.
  c.rejectionHistory.Observe(opposite,2*s,7*s,2*s-1,100,100);
  CHECK(c.GoldReversalMitigation(buy,2*s,4*s,6*s,80,120,8*s,at,count));CHECK(count==2);
  c.Capture(7*s);
  CHECK(c.GoldReversalMitigation(buy,2*s,7*s,8*s,80,120,8*s,at,count));CHECK(count==-1);
  // Looking only at the last two supporting structures would miss this interruption.
  TestContext broken(tf);
  broken.rejectionHistory.Observe(support,2*s,3*s,2*s-1,100,100);
  broken.rejectionHistory.Observe(opposite,3*s,4*s,3*s-1,100,100);
  broken.rejectionHistory.Observe(support,4*s,5*s,4*s-1,100,100);
  broken.rejectionHistory.Observe(support,5*s,6*s,5*s-1,100,100);
  broken.Capture(6*s);
  CHECK(broken.GoldReversalMitigation(buy,2*s,6*s,7*s,80,120,7*s,at,count));CHECK(count==-1);
  CHECK(broken.GoldReversalMitigation(buy,4*s,6*s,7*s,80,120,7*s,at,count));CHECK(count==2);
  TestContext empty(tf);empty.Capture(6*s);
  CHECK(empty.GoldReversalMitigation(buy,2*s,6*s,7*s,80,120,7*s,at,count));CHECK(count==0);
 }
 // Connected sweeps retain the original protected pivot across internal
 // structures, but never cross an opposite structure or a broken anchor.
 for(bool buy:{false,true})for(int tf:{1,3,5})for(int mode=0;mode<5;mode++){
  datetime s=PeriodSeconds(tf);TestContext c(tf);SGoldSweepSignal signal;
  string swept=buy?"BSL-Swept":"SSL-Swept",support=buy?"BL-BOS":"BR-BOS",opposite=buy?"BR-BOS":"BL-BOS";
  c.rejectionHistory.Observe(swept,s,3*s,s-1,100,100);
  c.rejectionHistory.Observe(support,2*s,3*s,s+1,buy?70:130,100);
  c.rejectionHistory.Observe(mode==1?opposite:support,3*s,4*s,2*s+1,100,100);
  c.rejectionHistory.Observe(swept,4*s,6*s,3*s+1,100,100);
  c.rejectionHistory.Observe(support,5*s,6*s,4*s+1,buy?90:110,100);
  c.times={4*s,6*s};c.lows={mode==2?60.:80.,1.};c.highs={mode==2?140.:120.,999.};
  if(mode==3)c.rejectionHistory.Observe(opposite,3*s,7*s,2*s+1,100,100); // Future rename cannot sever it.
  if(mode==4)c.rejectionHistory.Observe(opposite,s,5*s,s-1,100,100); // Prior sweep no longer exists at entry.
  CHECK(c.GoldSweepAtClose(6*s,signal));CHECK(signal.time==4*s);
  bool inherit=mode==0||mode==3;
  CHECK(signal.legStart==(inherit?s:4*s));CHECK(signal.pivotTime==(inherit?s+1:4*s+1));
  CHECK(signal.pivotPrice==(buy?(inherit?70:90):(inherit?130:110)));
 }
 // Actual market-structure renaming prints a sweep only on confirmation.
 for(int tf:{1,2,3,5,60})for(bool buy:{false,true}){
  datetime s=PeriodSeconds(tf);TestContext c(tf);SGoldSweepSignal signal;
  string support=buy?"BL-BOS":"BR-BOS",failed=buy?"BR-CHoCH":"BL-CHoCH",confirm=buy?"BL-CHoCH":"BR-CHoCH";
  auto capture=[&](datetime t){
   c.Capture(t);
   for(int n=0;n<c.ms->all_event_names.Total();n++)
    c.rejectionHistory.Observe(c.ms->all_event_names.At(n),c.ms->all_event_times.At(n),t+s,
        c.ms->all_event_origin_times.At(n),c.ms->all_event_origin_prices.At(n),c.ms->all_event_prices.At(n));
  };
  add(c,s,support);capture(s);
  c.ms->protected_level_time=s;c.ms->protected_level_price=buy?130:70; // Failed CHoCH has the WRONG side for sweep entry.
  add(c,2*s,failed);capture(2*s);CHECK(!c.GoldSweepAtClose(3*s,signal));
  c.ms->protected_level_time=2*s+1;c.ms->protected_level_price=buy?70:130; // Confirmation sets the sweep's protected side.
  add(c,3*s,confirm);capture(3*s);
  CHECK(!c.GoldSweepAtClose(4*s-1,signal));CHECK(c.GoldSweepAtClose(4*s,signal));
  CHECK(signal.available==4*s&&signal.time==2*s&&signal.pivotTime==2*s+1);
  CHECK(signal.pivotPrice==(buy?70:130)&&signal.direction==(buy?1:-1));
  CHECK(signal.sweepPrice==100); // Original horizontal sweep line, not protected pivot 70/130.
  c.ms->protected_level_time=4*s;c.ms->protected_level_price=999;
  CHECK(c.GoldSweepAtClose(4*s,signal));CHECK(signal.pivotPrice==(buy?70:130)); // Later live pivot cannot rewrite anchor.
  CHECK(!c.GoldSweepAtClose(5*s,signal));
  CHECK(c.GoldSignalClose(4*s)==4*s&&c.GoldSignalClose(10*s)==4*s); // Session-gap processing keeps the original close.
  CHECK(c.GoldSweepAtClose(4*s,signal));
  CHECK(c.GoldSweepStillValid(signal,4*s));
  // Actual shared rules replace the old sweep with CHoCH and rename its
  // successor to the opposite sweep. Gold must link this replacement.
  c.ms->protected_level_time=3*s;c.ms->protected_level_price=buy?130:70;
  add(c,4*s,failed);capture(4*s);SGoldSweepSignal replacement;
  CHECK(c.GoldSweepAtClose(5*s,replacement));CHECK(replacement.direction==-signal.direction);
  CHECK(c.GoldSweepReplaces(signal.time,signal.direction,replacement));
  CHECK(!c.GoldSweepReplaces(signal.time+1,signal.direction,replacement));
  CHECK(!c.GoldSweepReplaces(signal.time,-signal.direction,replacement));
  CHECK(!c.GoldSweepStillValid(signal,5*s));CHECK(c.GoldSweepStillValid(replacement,5*s));
  CHECK(c.GoldSweepStillValid(signal,4*s)); // No future renaming leaked backwards.
 }

 // The frozen mitigation snapshot also excludes an inside-IND source sweep.
 for(bool buy:{false,true}){
  TestContext c(1);string sw=buy?"SSL-Swept":"BSL-Swept",bos=buy?"BR-BOS":"BL-BOS";
  auto z=new CInducementZone();z->id="pivot-zone";z->isBullish=!buy;
  z->isInducement=true;z->isMitigated=false;z->zoneLow=90;z->zoneHigh=110;
  c.goldGuardInd.m_zones.Add(z);c.CaptureGoldSweepIndZones(60);
  c.rejectionHistory.Observe(sw,120,360,60,500);
  c.rejectionHistory.Observe(bos,300,360,180,100);
  c.ms->all_event_names.Add(sw);c.ms->all_event_times.Add(120);
  c.ms->all_event_names.Add(bos);c.ms->all_event_times.Add(300);
  c.Capture(300);datetime linked=0;
  CHECK(!c.LinkedSweepMitigation(buy,300,360,80,120,360,linked));
  // Retiring the zone later does not restore the sweep's blocking eligibility.
  z->isMitigated=true;c.CaptureGoldSweepIndZones(420);c.Capture(420);
  CHECK(!c.LinkedSweepMitigation(buy,300,480,80,120,480,linked));
  CHECK(c.SweepContinuation(buy,420)==0);
 }
 std::cout<<checks<<" Gold sweep-link / frozen-history / retirement checks passed\n";
}
'''

assert engine.index('ms.Update(i, times, highs, lows, closes, zz);') < engine.index('goldBuySweepLinks[i]=SweepContinuation')
assert 'CaptureGoldStructure(i,priorEventCount);' in engine
gate = engine.index('if(SkipEntryTFSweepLink(k,m_sim.run_time[i]))')
assert engine.index('FeedM1EntryBar(m_sim.rejectionRates') < gate < engine.index('if(!ReverseGoldTrades(')
assert gate < engine.index('if(!LastIndInStack(k,m_sim.run_time[i]))')
with tempfile.TemporaryDirectory(prefix='gold_sweep_link_') as folder:
    cpp, exe = Path(folder)/'test.cpp', Path(folder)/'test.exe'
    cpp.write_text(env['mock'] + env['source'] + support)
    subprocess.run(['C:/MinGW/bin/g++.exe', '-std=c++17', '-O0', '-fmax-errors=3', str(cpp), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)

assert engine.index('rejectionHistory.Observe(ms.all_event_names.At(e)') < engine.index('      CaptureGoldSweepIndZones(available);') < engine.index('      goldBuySweepLinks[i]=SweepContinuation')
