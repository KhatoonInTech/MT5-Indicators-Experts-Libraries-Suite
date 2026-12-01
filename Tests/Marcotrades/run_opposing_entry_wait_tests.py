"""Opposing-LB entry waits: production helpers, both engines and durable position state."""
from pathlib import Path
import re, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
base=root/'Tests/Marcotrades/run_opposing_sequence_tests.py'
env={'__file__':str(base)}
exec(compile(base.read_text().split("parts.append(r'"+"''\nint checks=",1)[0],str(base),'exec'),env)
parts=env['parts']
parts.append('struct CMarcoSLBuffer { static bool Distance(double p,double pip,double boundary,double &out){out=p*pip;return out>=0 && boundary>0;} };')
nearby=(root/'Include/Custom/Marcotrades/nearby_ind_wait.mqh').read_text(encoding='utf-8-sig')
parts.append(re.sub(r'^#include.*$','',nearby,flags=re.M))
parts.append(r'''
const int SYMBOL_POINT=999;
struct Point {datetime time;double price;};
struct Pivot {bool isHigh;Point *end;string ln;};
struct Pivots {std::vector<Pivot*> v;int Total(){return v.size();}Pivot* At(int i){return v.at(i);}};
struct ZigZag {Pivots pivots;Pivot *projection=nullptr;};
struct TestLB {bool sourceActive=true,isMitigated=false,isBullish=false;int touchCount=0;
 datetime setupTouchSampleTime=0,setupTouchTime=0,entryTriggerTime=60,m1PivotTime=0,m1ConfirmTime=0;double m1PivotPrice=0,zoneLow=100,zoneHigh=110;
 int pivotEntry=0,pivotWatch=0;string id="setup";SMarcoOpposingEntryWait opposingWait{};};
''')
for name,cls in [('marco_live_auto.mqh','LiveWait'),('marco_backtest.mqh','BacktestWait')]:
 source=(root/'Include/Custom/Marcotrades'/name).read_text(encoding='utf-8-sig')
 # Every normal/reversal order scan must pass the actual-touch gate first.
 scan=source[source.index('            ObserveSetupTouch(k,scanTick.time' if cls=='LiveWait' else '            ObserveSetupTouch(k,m_sim.run_time[closed_i]'):]
 assert scan.index('if(!SetupTouched(')<scan.index('ObserveOpposingEntry(')<scan.index('bool reversalEntry=')
 # The first CHoCH remains the pivot/SL source. Only its entry clock moves.
 assert 'firstPivotTime=reversalEvent.originTime; firstPivotPrice=reversalEvent.originPrice;' in source
 assert 'firstPivotConfirmTime=reversalEvent.available;' in source
 if cls=='LiveWait':
  assert 'forming[0].time!=CMarcoOpposingEntryWait::EntryAvailable(m_htf_lbs[k].opposingWait,reversalEvent)' in source
  assert '((reversalEntry || m_slLocation == SL_LOCATION_CONFIRM_PIVOT) && firstPivotPrice > 0.0)' in source
 else:
  assert 'if(reversalEntry || (m_entryTF != ENTRY_TF_LB && m_slLocation == SL_LOCATION_CONFIRM_PIVOT))' in source
 assert 'CMarcoSLBuffer::BufferedStop(m_symbol, slReference, m_slBufferPips, isBull, entryPx, slPx)' in source
 methods=[]
 for sig in ('   bool NearbyPending(', '   bool EntryUnavailable(', '   bool ObserveNearbyInd(', '   bool SetupTouched(', '   void ObserveSetupTouch(', '   CTradeRejectionHistory *MomentumHistory(', '   ZigZag *MomentumZigZag(', '   bool CaptureEntryMomentum(', '   bool MomentumReady(', '   void ObserveOpposingEntry(', '   void ObserveOpposingEntryBar(', '   bool ResolveOpposingEntry('):
  if sig not in source: continue
  start=source.index(sig);end=source.index('{',start)+1;depth=1
  while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
  method=source[start:end].replace('m1LBContext.','m1LBContext->').replace('zzEntry.','zzEntry->').replace('pivotZZ.','pivotZZ->').replace('pivot.end.','pivot->end->').replace('pivot.','pivot->')
  method=method.replace('context.history','context->history').replace('context.tf','context->tf').replace('context.zz','context->zz')
  method=method.replace('::ConsiderMomentum(state,context->history,','::ConsiderMomentum(state,context->history,')
  method=method.replace('rawExitHistory,history,','rawExitHistory,*history,')
  methods.append(method)
 parts.append('class '+cls+''' {public:
 // Sequence eligibility is covered by run_setup_touch_sequence_tests.py.
 bool StackTouchAllowed(int,datetime,datetime){return true;} // Isolated policy; tested in run_lb_stack_tests.py.
 bool SetupTouchSequenceReady(int,datetime){return true;}
 CMarcoMomentumContexts m_momentumContexts; bool EnsureMomentumContexts(datetime now){return m_momentumContexts.Advance(now);}
 bool m_applyEntryPolicyToPreventionExits=true;int m_tradeTF=3;double m_slBufferPips=2;
 string m_symbol="TEST";TestLB m_htf_lbs[1];CTradeRejectionHistory m_htfRawExit;
 EntryContext context;EntryContext *m1LBContext=&context;ZigZag zz;ZigZag *zzEntry=&zz;
 ZigZag setupZZ;ZigZag *zzHtf=&setupZZ;struct {ZigZag *zzHtf;} m_sim{&setupZZ};
 datetime m_last_entry_bar=0;double m_last_entry_close=0;
 int entryFrame=1; int EntryFrame(){return entryFrame;}
 double GetPipSize(string){return 1;}
'''+'\n'.join(methods)+'\n};')
parts.append(r'''
int checks=0;
void checkAt(bool ok,int line){checks++;if(!ok){std::cerr<<"check "<<checks<<" line "<<line<<" failed\n";std::exit(1);}}
#define check(x) checkAt((x),__LINE__)
void eq(double a,double b){check(std::abs(a-b)<1e-8);}
void seed(CTradeRejectionHistory &h,bool bull,int chain=0,bool sweep=false,int zoneAvailable=660){
 h.Observe(bull?(sweep?"SSL-Swept":"BR-CHoCH"):(sweep?"BSL-Swept":"BL-CHoCH"),600,660,540,bull?125:85,105);
 h.BeginZones();h.Zone("opposing",!bull,bull?120:80,bull?130:90,540,0,600,zoneAvailable);h.EndZones(zoneAvailable);
 for(int i=0;i<chain;i++)h.Observe(bull?"BR-BOS":"BL-BOS",660+i*60,720+i*60,650+i*60,50,50);
}
void reversal(CTradeRejectionHistory &h,bool bull,int t=1200,int available=1260){
 h.Observe(bull?"BL-CHoCH":"BR-CHoCH",t,available,t-20,bull?101:109,105);
}
SMarcoTPPlan plan(bool bull){SMarcoTPPlan p;check(CMarcoStagedTP::Build(p,bull,105,bull?90:120,bull?125:85,bull?135:75,1,2,0,.01,2));return p;}
template<class Engine> void touchGateCases(){
 for(bool bull:{false,true}){
  Engine e;e.m_htf_lbs[0].isBullish=bull;seed(e.context.rawExitHistory,bull);
  // SL-buffer contact and a fresh reversal do not arm an untouched setup.
  e.ObserveOpposingEntry(0,840,bull?111:99,bull?111:99,840,1);
  check(!e.SetupTouched(0,840));check(!e.m_htf_lbs[0].opposingWait.required);
  e.ObserveOpposingEntryBar(0,900,bull?113:99,bull?114:99,bull?111:97,bull?112:98);
  check(!e.SetupTouched(0,960));check(!e.m_htf_lbs[0].opposingWait.required);
  reversal(e.context.rawExitHistory,bull);e.m_last_entry_bar=1200;
  Point point{1180,bull?101.:109.};Pivot pivot{!bull,&point,"locked"};e.zz.pivots.v.push_back(&pivot);
  SRejectionEvent event;check(!e.ResolveOpposingEntry(0,1260,105,event));
  // Pre-qualification wick does not activate the setup, exact boundary does.
  Engine pre;pre.m_tradeTF=1;pre.m_htf_lbs[0].isBullish=bull;
  pre.ObserveSetupTouch(0,119,100,110,300);check(!pre.SetupTouched(0,300));
  pre.ObserveSetupTouch(0,120,bull?110:100,bull?110:100,300);
  check(!pre.SetupTouched(0,299));check(pre.SetupTouched(0,300));
  // Policy disabled still observes the actual touch for normal execution.
  Engine normal;normal.m_applyEntryPolicyToPreventionExits=false;
  normal.ObserveOpposingEntryBar(0,900,115,116,99,114);
  check(normal.SetupTouched(0,960));check(!normal.m_htf_lbs[0].opposingWait.required);
  // No fabricated touch across a gap: a quote wholly beyond the zone is not contact.
  Engine gap;gap.ObserveSetupTouch(0,900,95,95,900);check(!gap.SetupTouched(0,900));
 }
}
template<class Engine> void engineCases(){
 for(bool bull:{false,true})for(int tf:{1,3})for(bool sweep:{false,true})for(int chain:{0,1,2}){
  Engine e;e.m_htf_lbs[0].isBullish=bull;
  auto &h=tf==1?e.context.rawExitHistory:e.m_htfRawExit;seed(h,bull,chain,sweep);
  e.ObserveOpposingEntry(0,1080,105,105,1080,tf);
  check(e.m_htf_lbs[0].opposingWait.required);check(e.m_htf_lbs[0].opposingWait.waiting);
  eq(e.m_htf_lbs[0].opposingWait.since,1080);eq(e.m_htf_lbs[0].touchCount,0);check(!e.m_htf_lbs[0].isMitigated);
  reversal(e.context.rawExitHistory,bull);e.m_last_entry_bar=1200;e.m_last_entry_close=105;
  Point point{1180,bull?101.:109.};Pivot pivot{!bull,&point,"locked"};e.zz.pivots.v.push_back(&pivot);
  SRejectionEvent event;
  check(!e.ResolveOpposingEntry(0,1259,105,event));check(e.ResolveOpposingEntry(0,1260,105,event));
  check(!e.ResolveOpposingEntry(0,1320,105,event)); // expired event cannot be replayed
  check(e.ResolveOpposingEntry(0,1260,bull?113:97,event)); // fill may be outside the band
  e.m_last_entry_close=bull?113:97;check(e.ResolveOpposingEntry(0,1260,bull?114:96,event));e.m_last_entry_close=105;
  check(!e.ResolveOpposingEntry(0,1260,0,event));
  for(double swing:{97.99,98.,112.,112.01}){
   e.context.rawExitHistory.Reset();e.context.rawExitHistory.Observe(bull?"BL-CHoCH":"BR-CHoCH",1200,1260,1180,swing,105);
   point.price=swing;check(e.ResolveOpposingEntry(0,1260,bull?114:96,event)==(swing>=98 && swing<=112));
  }
  e.context.rawExitHistory.Reset();reversal(e.context.rawExitHistory,bull);point.price=bull?101.:109.;
  point.time=1190;check(!e.ResolveOpposingEntry(0,1260,105,event));point.time=1180; // replaced pivot
  e.zz.projection=&pivot;check(!e.ResolveOpposingEntry(0,1260,105,event));e.zz.projection=nullptr;
  e.m_applyEntryPolicyToPreventionExits=false;check(!e.ResolveOpposingEntry(0,1260,105,event));
 }
 for(bool bull:{false,true}){
  Engine e;e.m_htf_lbs[0].isBullish=bull;seed(e.context.rawExitHistory,bull);
  e.m_applyEntryPolicyToPreventionExits=false;e.ObserveOpposingEntry(0,840,105,105,840,1);
  check(!e.m_htf_lbs[0].opposingWait.required);e.m_applyEntryPolicyToPreventionExits=true;
  e.m_htf_lbs[0].isMitigated=true;e.ObserveOpposingEntry(0,840,105,105,840,1);check(!e.m_htf_lbs[0].opposingWait.required);
  e.m_htf_lbs[0].isMitigated=false;e.ObserveOpposingEntry(0,840,105,105,840,1);
  e.ObserveOpposingEntry(0,900,bull?113:97,bull?113:97,900,1);check(e.m_htf_lbs[0].opposingWait.waiting);check(e.m_htf_lbs[0].opposingWait.required);
  e.ObserveOpposingEntry(0,960,105,105,960,1);check(e.m_htf_lbs[0].opposingWait.waiting);eq(e.m_htf_lbs[0].opposingWait.since,840);eq(e.m_htf_lbs[0].touchCount,0);
  // A touch and a reversal can occur within the same completed candle.
  Engine same;same.m_htf_lbs[0].isBullish=bull;seed(same.context.rawExitHistory,bull);
  same.ObserveOpposingEntryBar(0,900,bull?113:97,bull?113:111,bull?99:97,105);
  check(same.m_htf_lbs[0].opposingWait.waiting);
  reversal(same.context.rawExitHistory,bull,900,960);same.m_last_entry_bar=900;same.m_last_entry_close=105;
  Point point{880,bull?101.:109.};Pivot pivot{!bull,&point,"locked"};same.zz.pivots.v.push_back(&pivot);
  SRejectionEvent signal;check(same.ResolveOpposingEntry(0,960,105,signal));
  // A tick can start a wait partway through that same candle.
  same.m_htf_lbs[0].opposingWait.since=930;check(same.ResolveOpposingEntry(0,960,105,signal));
  same.m_htf_lbs[0].isMitigated=true;check(!same.ResolveOpposingEntry(0,960,105,signal));
  // A source created at the HTF close cannot be used earlier in its candle.
  Engine future;future.m_htf_lbs[0].isBullish=bull;seed(future.m_htfRawExit,bull,0,false,960);
  future.ObserveOpposingEntryBar(0,900,105,110,100,105);check(!future.m_htf_lbs[0].opposingWait.required);
  future.ObserveOpposingEntry(0,960,105,105,960,3);check(future.m_htf_lbs[0].opposingWait.required);
  // Reconstructing the same closed input after restart yields the same wait.
  Engine replay;replay.m_htf_lbs[0].isBullish=bull;seed(replay.context.rawExitHistory,bull);
  replay.ObserveOpposingEntryBar(0,900,bull?113:97,bull?113:111,bull?99:97,105);
  check(replay.m_htf_lbs[0].opposingWait.waiting);eq(replay.m_htf_lbs[0].opposingWait.since,900);
  // Real call order: leave the band during the CHoCH candle, observe the
  // outside close, then scan the executable quote. Only the swing is in-band.
  Engine outside;outside.m_htf_lbs[0].isBullish=bull;seed(outside.context.rawExitHistory,bull);
  outside.ObserveOpposingEntry(0,840,105,105,840,1);
  outside.ObserveOpposingEntryBar(0,900,105,bull?114:110,bull?100:96,bull?114:96);
  reversal(outside.context.rawExitHistory,bull,900,960);outside.m_last_entry_bar=900;outside.m_last_entry_close=bull?114:96;
  outside.zz.pivots.v.push_back(&pivot);
  outside.ObserveOpposingEntry(0,960,bull?114:96,bull?114:96,960,1);
  check(outside.ResolveOpposingEntry(0,960,bull?115:95,signal));
  outside.m_htf_lbs[0].sourceActive=false;check(!outside.ResolveOpposingEntry(0,960,105,signal));
  outside.m_htf_lbs[0].sourceActive=true;outside.m_htf_lbs[0].touchCount=1;
  check(!outside.ResolveOpposingEntry(0,960,105,signal));
  // An older HTF catch-up sample cannot cancel the newer wait.
  e.ObserveOpposingEntry(0,780,97,97,840,3);check(e.m_htf_lbs[0].opposingWait.waiting);
 }
}



// M1, intermediate-only, setup-only and simultaneous qualification use ONE
// selected TF followed by a strictly later M1 candle, for BUY and SELL alike.
template<class Engine> void momentumCases(){
 for(bool bull:{false,true})for(int count:{3,4,6})for(int source:{1,2,3,4})for(int tf:{5,15})for(string kind:{"BOS","CHoCH"}){
  Engine e;e.m_tradeTF=tf;e.m_htf_lbs[0].isBullish=bull;
  CMarcoMomentumContext middle;middle.tf=3;ZigZag middleZZ;middle.zz=&middleZZ;e.m_momentumContexts.v.push_back(&middle);
  CMarcoMomentumContext m4;m4.tf=4;ZigZag m4ZZ;m4.zz=&m4ZZ;e.m_momentumContexts.v.push_back(&m4);
  if(source==1||source==4)seed(e.context.rawExitHistory,bull,count-1);
  if(source==2||source==4)seed(middle.history,bull,count-1);
  if(source==3||source==4)seed(e.m_htfRawExit,bull,count-1);
  e.ObserveOpposingEntry(0,1080,105,105,1080,tf);e.ObserveOpposingEntry(0,1080,105,105,1080,1);
  auto &w=e.m_htf_lbs[0].opposingWait;eq(w.momentumCount,count);eq(w.momentumTouch,1080);
  if(count==3){
   // Intermediate runs of only three do not activate the new gate.
   if(source!=2){check(w.required);reversal(e.context.rawExitHistory,bull);e.m_last_entry_bar=1200;
    Point point{1180,bull?101.:109.};Pivot pivot{!bull,&point,"locked"};e.zz.pivots.v.push_back(&pivot);
    SRejectionEvent signal;check(e.ResolveOpposingEntry(0,1260,105,signal));}
   else check(!w.required);
   continue;
  }
  int selected=source==1?1:source==2?3:tf;eq(w.momentumTF,selected);eq(w.momentumSelectedCount,count);check(w.required);
  // Strong momentum appearing on another TF AFTER touch cannot change selection.
  seed(m4.history,bull,6,false,1100);
  e.ObserveOpposingEntry(0,1140,105,105,1140,1);eq(w.momentumTF,selected);
  auto &h=selected==1?e.context.rawExitHistory:selected==tf?e.m_htfRawExit:middle.history;
  ZigZag &zz=selected==1?e.zz:selected==tf?e.setupZZ:middleZZ;
  int first=1800,closed=first+selected*60;
  Point point{1780,bull?102.:108.};Pivot pivot{!bull,&point,"locked"};zz.pivots.v.push_back(&pivot);
  // Protected reference intentionally differs from the break line and M1 successor.
  h.Observe((bull?"BL-":"BR-")+kind,first,closed,1780,point.price,555);
  if(selected!=1)e.context.rawExitHistory.Observe(bull?"BL-BOS":"BR-BOS",closed-60,closed,closed-80,105,105);
  e.m_last_entry_bar=closed-60;e.ObserveOpposingEntry(0,closed,115,115,closed,1);
  SRejectionEvent signal;check(!e.ResolveOpposingEntry(0,closed,105,signal));eq(w.momentumFirst.time,first);
  // A second selected-TF structure is not required; only M1 now completes entry.
  int second=closed+60,ready=second+60;
  e.context.rawExitHistory.Observe((bull?"BL-":"BR-")+kind,second,ready,second-20,106,106);
  e.m_last_entry_bar=second;check(!e.ResolveOpposingEntry(0,ready-1,105,signal));
  check(e.ResolveOpposingEntry(0,ready,bull?115:95,signal));
  eq(CMarcoOpposingEntryWait::EntryAvailable(w,signal),ready);eq(signal.time,first);
  eq(signal.originTime,1780);eq(signal.originPrice,point.price);eq(signal.available,closed);
  point.price+=1;check(!e.ResolveOpposingEntry(0,ready+1,105,signal));point.price-=1;
  zz.projection=&pivot;check(!e.ResolveOpposingEntry(0,ready+1,105,signal));zz.projection=nullptr;
  e.m_htf_lbs[0].isMitigated=true;check(!e.ResolveOpposingEntry(0,ready+1,105,signal));e.m_htf_lbs[0].isMitigated=false;
  e.m_htf_lbs[0].touchCount=1;check(!e.ResolveOpposingEntry(0,ready+1,105,signal));e.m_htf_lbs[0].touchCount=0;
  check(!e.ResolveOpposingEntry(0,ready+60,105,signal));eq(w.momentumFirst.time,0);
 }
 for(bool bull:{false,true})for(int failure:{0,1,2,3,4}){
  Engine e;e.m_htf_lbs[0].isBullish=bull;seed(e.m_htfRawExit,bull,3);
  e.ObserveOpposingEntry(0,1080,105,105,1080,3);
  reversal(e.m_htfRawExit,bull,1800,1980);e.ObserveOpposingEntry(0,1980,105,105,1980,1);
  Point point{1780,bull?101.:109.};Pivot pivot{!bull,&point,"locked"};e.setupZZ.pivots.v.push_back(&pivot);
  if(failure==0)e.context.rawExitHistory.Observe(bull?"BR-BOS":"BL-BOS",1980,2040,1960,105,105);
  if(failure==1)e.m_htfRawExit.Observe(bull?"SSL-Swept":"BSL-Swept",1800,2040,1780,point.price,105);
  if(failure==2)e.m_htfRawExit.Observe(bull?"BR-CHoCH":"BL-CHoCH",1980,2160,1960,105,105);
  if(failure==3)e.context.rawExitHistory.Observe(bull?"BSL-Swept":"SSL-Swept",1980,2040,1960,105,105);
  if(failure==4)e.m_htfRawExit.Observe(bull?"BSL-Swept":"SSL-Swept",1800,2040,1780,point.price,105);
  e.context.rawExitHistory.Observe(bull?"BL-BOS":"BR-BOS",2160,2220,2140,105,105);
  e.m_last_entry_bar=2160;SRejectionEvent signal;check(!e.ResolveOpposingEntry(0,2220,105,signal));
  eq(e.m_htf_lbs[0].opposingWait.momentumFirst.time,0);
  check(!e.ResolveOpposingEntry(0,2221,105,signal));
  reversal(e.m_htfRawExit,bull,2520,2700);point.time=2500;
  e.ObserveOpposingEntry(0,2700,105,105,2700,1);
  e.context.rawExitHistory.Observe(bull?"BL-BOS":"BR-BOS",2700,2760,2700,105,105);e.m_last_entry_bar=2700;
  check(e.ResolveOpposingEntry(0,2760,105,signal));eq(signal.time,2520);
 }
 // Prefer highest qualifying duration, NOT biggest count. M4 participates.
 for(bool bull:{false,true}){
  Engine e;e.m_tradeTF=5;e.m_htf_lbs[0].isBullish=bull;
  CMarcoMomentumContext m2,m3,m4;m2.tf=2;m3.tf=3;m4.tf=4;
  e.m_momentumContexts.v={&m4,&m2,&m3}; // deliberately unsorted
  seed(e.context.rawExitHistory,bull,6);seed(m2.history,bull,6);seed(m3.history,bull,5);seed(m4.history,bull,3);
  e.ObserveOpposingEntry(0,1080,105,105,1080,5);
  eq(e.m_htf_lbs[0].opposingWait.momentumTF,4);eq(e.m_htf_lbs[0].opposingWait.momentumSelectedCount,4);
  // Source available only after touch must not qualify retroactively.
  Engine late;late.m_tradeTF=5;late.m_htf_lbs[0].isBullish=bull;late.m_momentumContexts.v={&m4};
  m4.history.Reset();seed(m4.history,bull,3,false,1100);
  late.ObserveOpposingEntry(0,1080,105,105,1080,5);check(!late.m_htf_lbs[0].opposingWait.required);
  late.ObserveOpposingEntry(0,1200,105,105,1200,5);check(!late.m_htf_lbs[0].opposingWait.required);
  // An incomplete history collection cannot freeze a partial result.
  Engine absent;absent.m_htf_lbs[0].isBullish=bull;seed(absent.context.rawExitHistory,bull,3);
  absent.m_momentumContexts.available=false;absent.ObserveOpposingEntry(0,1080,105,105,1080,3);
  eq(absent.m_htf_lbs[0].opposingWait.momentumTouch,0);
  absent.m_momentumContexts.available=true;absent.ObserveOpposingEntry(0,1140,105,105,1140,3);
  eq(absent.m_htf_lbs[0].opposingWait.momentumTouch,1080);eq(absent.m_htf_lbs[0].opposingWait.momentumTF,1);
 }
 // At most three at touch: later continuation does not activate this gate.
 for(int source:{1,2}){
  Engine e;auto &h=source==1?e.context.rawExitHistory:e.m_htfRawExit;seed(h,false,1);
  e.ObserveOpposingEntry(0,840,105,105,840,source==1?1:3);eq(e.m_htf_lbs[0].opposingWait.momentumCount,2);
  for(int i=0;i<5;i++)h.Observe("BL-BOS",840+i*60,900+i*60,820+i*60,50,50);
  e.ObserveOpposingEntry(0,1200,105,105,1200,source==1?1:3);eq(e.m_htf_lbs[0].opposingWait.momentumCount,2);
 }
}

void momentumHistoryCases(){
 for(bool bull:{false,true}){
  CTradeRejectionHistory h;seed(h,bull,3);SMarcoOpposingEntryWait w{};
  CMarcoOpposingEntryWait::CaptureMomentum(w,h,h,1,bull,839);eq(w.momentumCount,3); // Fourth event is not closed yet.
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,h,h,1,bull,840);eq(w.momentumCount,4);
  // As-of touch versions survive a later change of historical labels.
  h.Observe(bull?"BL-CHoCH":"BR-CHoCH",720,1000,700,50,50);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,h,h,1,bull,840);eq(w.momentumCount,4);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,h,h,1,bull,1080);check(w.momentumCount<4);
  CTradeRejectionHistory absent;
  for(int i=0;i<6;i++)absent.Observe(bull?"BR-BOS":"BL-BOS",600+i*60,660+i*60,580+i*60,50,50);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,absent,absent,1,bull,1080);eq(w.momentumCount,0);
  // A source link anywhere in the uninterrupted run validates its full count.
  absent.BeginZones();absent.Zone("new",!bull,100,110,880,0,900,960);absent.EndZones(960);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,absent,absent,1,bull,1080);eq(w.momentumCount,6);
  CTradeRejectionHistory future;seed(future,bull,3,false,1100);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,future,future,1,bull,1080);eq(w.momentumCount,0);
  CTradeRejectionHistory dead;seed(dead,bull,3);dead.BeginZones();dead.EndZones(1000);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,dead,dead,1,bull,1080);eq(w.momentumCount,0);
  // Both ordinary and entry-vetoed RAW-GUARD source histories participate as before.
  CTradeRejectionHistory raw;seed(raw,bull,3);raw.BeginZones();raw.Zone("opposing",!bull,bull?120:80,bull?130:90,540,0,600,660,true);raw.EndZones(660);
  w={};CMarcoOpposingEntryWait::CaptureMomentum(w,raw,raw,1,bull,1080);eq(w.momentumCount,4);
 }
}

void retainedMomentumCases(){
 for(bool bull:{false,true})for(int tf:{1,2,3,4,5,15}){
  string pro=bull?"BL-BOS":"BR-BOS",opp=bull?"BR-BOS":"BL-BOS";
  CTradeRejectionHistory h,m1;seed(h,bull,3);
  auto count=[&](int at){return CMarcoOpposingEntryWait::LinkedMomentum(h,tf==1?h:m1,bull,at,tf);};
  h.Observe(pro,1200,1200+tf*60,1180,105,105);
  int closed=1200+tf*60;
  eq(count(closed),4); // A single pro-position structure before touch preserves the run.
  auto &second=tf==1?h:m1;
  second.Observe(pro,closed,closed+60,closed-60,105,105);
  eq(count(closed+60),4); // Later confirmation, overlapping origin: no reset.
  second.Observe(pro,closed+120,closed+180,closed,105,105);
  eq(count(closed+179),4);eq(count(closed+180),0); // New origin at close boundary qualifies.
  h.Observe(opp,closed+240,closed+300,closed+220,50,50);
  h.BeginZones();h.Zone("new",!bull,45,55,closed+220,0,closed+240,closed+300);h.EndZones(closed+300);
  eq(count(closed+300),1); // Only a completed pair restarts the count.
 }
 for(bool bull:{false,true}){
  CTradeRejectionHistory h,m1;seed(h,bull,3);string pro=bull?"BL-BOS":"BR-BOS",opp=bull?"BR-BOS":"BL-BOS";
  h.Observe(pro,1200,1320,1180,105,105);
  m1.Observe(opp,1320,1380,1300,50,50); // Reversal fails before a qualifying M1 structure.
  m1.Observe(pro,1440,1500,1400,105,105);
  h.Observe(opp,1560,1680,1540,50,50);
  // Replacement LB preserves the entire existing run, including the old LB's structures.
  h.BeginZones();h.Zone("replacement",!bull,45,55,1540,0,1560,1680);h.EndZones(1680);
  eq(CMarcoOpposingEntryWait::LinkedMomentum(h,m1,bull,1680,2),5);
  h.Observe(opp,1680,1800,1660,50,50);
  eq(CMarcoOpposingEntryWait::LinkedMomentum(h,m1,bull,1800,2),6);
  eq(CMarcoOpposingEntryWait::LinkedMomentum(h,m1,bull,1800,2),6); // No repeat counting.
 }
}

template<class Engine>void nonoverlapEntryCases(){
 for(bool bull:{false,true})for(int tf:{2,3,4,5}){
  Engine e;e.m_tradeTF=tf;e.m_htf_lbs[0].isBullish=bull;seed(e.m_htfRawExit,bull,3);
  e.ObserveOpposingEntry(0,1080,105,105,1080,tf);
  int closed=1800+tf*60;reversal(e.m_htfRawExit,bull,1800,closed);
  Point point{1780,bull?101.:109.};Pivot pivot{!bull,&point,"locked"};e.setupZZ.pivots.v.push_back(&pivot);
  e.ObserveOpposingEntry(0,closed,105,105,closed,1);
  e.context.rawExitHistory.Observe(bull?"BL-BOS":"BR-BOS",closed+60,closed+120,closed-60,105,105);
  e.m_last_entry_bar=closed+60;SRejectionEvent signal;
  check(!e.ResolveOpposingEntry(0,closed+120,105,signal));eq(e.m_htf_lbs[0].opposingWait.momentumFirst.time,1800);
  e.context.rawExitHistory.Observe(bull?"BL-BOS":"BR-BOS",closed+180,closed+240,closed,105,105);
  e.m_last_entry_bar=closed+180;check(e.ResolveOpposingEntry(0,closed+240,105,signal));eq(signal.originTime,1780);
 }
}

void failedCases(){
 for(bool bull:{false,true})for(string nextKind:{"CHoCH","BOS"}){
  auto p=plan(bull);p.reversalEntryEvent=1200;CTradeRejectionHistory h;reversal(h,bull);
  h.Observe(bull?"SSL-Swept":"BSL-Swept",1200,1380,1180,bull?101:109,105);
  h.Observe((bull?"BR-":"BL-")+nextKind,1320,1380,1300,105,105);
  SMarcoSequenceSignal a{};
  check(!CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1379,bull?103:107,a));
  check(CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1380,bull?103:107,a));
  eq(a.action,2);eq(a.share,1);check(p.sequence.pending);eq(p.sequence.step,2);
  check(!CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1381,bull?103:107,a));
  // Other entries and unrelated sweeps must not acquire this new full exit.
  p=plan(bull);check(!CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1380,bull?103:107,a));
  p.reversalEntryEvent=1199;check(!CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1380,bull?103:107,a));
  for(double price:{105.,bull?107.:103.}){p=plan(bull);p.reversalEntryEvent=1200;check(!CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1380,price,a));check(p.reversalEntryDone);}
  // Entry-direction BOS alone cannot close any volume.
  p=plan(bull);p.reversalEntryEvent=1200;h.Reset();reversal(h,bull);h.Observe(bull?"BL-BOS":"BR-BOS",1320,1380,1300,105,105);
  check(!CMarcoOpposingEntryWait::FailedEntry(h,p,1260,1380,bull?103:107,a));check(p.reversalEntryDone);eq(p.remaining,1);check(!p.sequence.pending);
 }
}
void recoveryCases(){
 for(bool bull:{false,true}){
  files.clear();handles.clear();SMarcoLiveTPState state{};state.pendingStage=-1;state.lots=4;state.riskCash=60;state.plan=plan(bull);state.plan.reversalEntryEvent=1200;
  state.extension.seen="M3|zone";check(CMarcoLiveStagedTP::Save(magic,identifier,state));SMarcoLiveTPState loaded;
  check(CMarcoLiveStagedTP::Load(magic,identifier,loaded));eq(loaded.plan.reversalEntryEvent,1200);check(!loaded.plan.reversalEntryDone);check(loaded.extension.seen==state.extension.seen);
  CTradeRejectionHistory h;reversal(h,bull);h.Observe(bull?"SSL-Swept":"BSL-Swept",1200,1380,1180,105,105);h.Observe(bull?"BR-CHoCH":"BL-CHoCH",1320,1380,1300,105,105);
  SMarcoSequenceSignal a{};check(CMarcoOpposingEntryWait::FailedEntry(h,loaded.plan,1260,1380,bull?103:107,a));
  check(CMarcoLiveStagedTP::Save(magic,identifier,loaded));check(CMarcoLiveStagedTP::Load(magic,identifier,state));check(state.plan.reversalEntryDone);check(state.plan.sequence.pending);eq(state.plan.sequence.share,1);
  volume=4;bid=ask=bull?103:107;sl=bull?90:120;tp=bull?135:75;sends=0;mode=1;clockNow=1380;CTrade trade;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(volume,4);
  check(CMarcoLiveStagedTP::Load(magic,identifier,state));check(state.plan.sequence.pending);
  mode=0;clockNow+=6;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(volume,0);

  state={};state.pendingStage=-1;state.lots=4;state.riskCash=60;state.plan=plan(bull);
  state.plan.reversalEntryEvent=1200;state.plan.reversalEntryTF=3;
  check(CMarcoLiveStagedTP::Save(magic,identifier,state));check(CMarcoLiveStagedTP::Load(magic,identifier,loaded));eq(loaded.plan.reversalEntryTF,3);
  check(!CMarcoOpposingEntryWait::FailedEntry(h,loaded.plan,1260,1380,bull?103:107,a)); // M1 timestamp collision is not the setup event.
  check(CMarcoOpposingEntryWait::FailedEntry(h,loaded.plan,1260,1380,bull?103:107,a,3));eq(a.tf,3);
  check(CMarcoLiveStagedTP::Save(magic,identifier,state));
  auto &v6data=files[CMarcoLiveStagedTP::Path(magic,identifier)];v6data.resize(448);int32_t v6=6;std::memcpy(v6data.data(),&v6,4);
  check(CMarcoLiveStagedTP::Load(magic,identifier,loaded));eq(loaded.plan.reversalEntryTF,1);eq(loaded.plan.reversalEntryEvent,1200);
  // v5 positions migrate with the extension disabled, preserving their old plan.
  state={};state.pendingStage=-1;state.lots=4;state.riskCash=60;state.plan=plan(bull);check(CMarcoLiveStagedTP::Save(magic,identifier,state));
  auto &old=files[CMarcoLiveStagedTP::Path(magic,identifier)];old.resize(436);int32_t v5=5;std::memcpy(old.data(),&v5,4);
  check(CMarcoLiveStagedTP::Load(magic,identifier,loaded));eq(loaded.plan.reversalEntryEvent,0);eq(loaded.plan.remaining,1);eq(files[CMarcoLiveStagedTP::Path(magic,identifier)].size(),676);
 }
}
int main(){
 touchGateCases<LiveWait>();touchGateCases<BacktestWait>();
 engineCases<LiveWait>();engineCases<BacktestWait>();failedCases();recoveryCases();
 momentumCases<LiveWait>();momentumCases<BacktestWait>();momentumHistoryCases();
 retainedMomentumCases();nonoverlapEntryCases<LiveWait>();nonoverlapEntryCases<BacktestWait>();
 
 for(bool bull:{false,true}){
  CTradeRejectionHistory h;SRejectionEvent e;string id;seed(h,bull,2,false,900);
  check(!CMarcoOpposingEntryWait::OpposingSource(h,bull,899,1,e,id));check(CMarcoOpposingEntryWait::OpposingSource(h,bull,900,1,e,id));
  h.Observe(bull?"BL-CHoCH":"BR-CHoCH",960,1020,940,105,105);check(!CMarcoOpposingEntryWait::OpposingSource(h,bull,1020,1,e,id));
  h.Observe(bull?"BR-BOS":"BL-BOS",1080,1140,1060,50,50);check(!CMarcoOpposingEntryWait::OpposingSource(h,bull,1140,1,e,id));
 }
 std::cout<<checks<<" opposing-entry wait assertions passed\n";
}
''')
with tempfile.TemporaryDirectory(prefix='marco_opposing_wait_') as tmp:
 cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe';cpp.write_text('\n'.join(parts),encoding='utf-8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
 # A regression to allowing CHoCH-only entry with four linked structures must fail.
 original='if(state.momentumCount<=3) return FirstReady'
 broken='\n'.join(parts).replace(original,'if(state.momentumCount<=4) return FirstReady')
 assert broken!='\n'.join(parts)
 cpp.write_text(broken,encoding='utf-8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 result=subprocess.run([str(exe)],capture_output=True,text=True)
 assert result.returncode!=0 and 'failed' in result.stderr,result
 print('PASS: allowing first-CHoCH entry after four linked M1 structures fails the regression')
