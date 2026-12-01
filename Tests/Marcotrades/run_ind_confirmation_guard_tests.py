"""Opposite-IND confirmation guard: production policy and actual entry resolvers."""
from pathlib import Path
import subprocess, tempfile
import re
root=Path(__file__).resolve().parents[2]
base=root/'Tests/Marcotrades/run_opposing_entry_wait_tests.py'
prefix=base.read_text().split("parts.append(r'"+"''\nint checks=",1)[0]
# Gold IND entries intentionally bypass these waits; its dedicated tests cover that policy.
env={'__file__':str(base)}
exec(compile(prefix,str(base),'exec'),env)
parts=env['parts']
parts.append(r'''
template<class T>struct CaptureArray{std::vector<T> v;int Total(){return v.size();}T At(int i){return v.at(i);}};
struct CInducementZone{string id="IND";double zoneLow=100,zoneHigh=110;bool isInducement=true,isMitigated=true,isBullish=false;datetime qualifiedTime=900,mitigationTime=1100;};
struct CInducementLogic{CaptureArray<CInducementZone*> m_zones;};
struct CMarketStructure{CaptureArray<string> all_event_names;CaptureArray<datetime> all_event_times,all_event_origin_times;CaptureArray<double> all_event_origin_prices,all_event_prices;};
struct CLiquidityBlock{string id;bool isBullish;double zoneLow,zoneHigh;datetime createdTime,mitigationTime,causalChochTime;};
struct CLiquidityBlockLogic{CaptureArray<CLiquidityBlock*> m_exit_sources,m_candidates;};
''')
capture=(root/'Include/Custom/Marcotrades/raw_exit_context.mqh').read_text(encoding='utf-8-sig')
capture=re.sub(r'^#include.*$','',capture,flags=re.M)
for pointer in ('ms','lbs','ind','zone','lb'):
 capture=capture.replace(pointer+'.',pointer+'->')
capture=capture.replace(',history.',',history.')
parts.append(capture)
parts.append(r'''
int checks=0;
void checkAt(bool ok,int line){checks++;if(!ok){std::cerr<<"failed line "<<line<<" check "<<checks<<"\n";std::exit(1);}}
#define check(x) checkAt((x),__LINE__)
void add(CTradeRejectionHistory &h,bool bull,int t,int origin=0,double price=105){
 h.Observe(bull?"BL-CHoCH":"BR-CHoCH",t,t+60,origin?origin:t-60,price,105);
}
SMarcoOpposingEntryWait initial(){SMarcoOpposingEntryWait s{};s.required=true;s.waiting=true;s.since=900;return s;}
bool ready(SMarcoOpposingEntryWait &s,CTradeRejectionHistory &h,bool bull,int now,SRejectionEvent &e){
 return CMarcoOpposingEntryWait::Ready(s,h,h,1,bull,now,100,110,0,e);
}
void policy(bool bull){
 CTradeRejectionHistory h;SRejectionEvent e{};auto s=initial();
 add(h,bull,1200,1000);check(ready(s,h,bull,1260,e)); // clean baseline
 h.ObserveIndMitigation(bull,1100,1140);check(ready(s,h,bull,1260,e)); // same side ignored
 h.ObserveIndMitigation(!bull,900,960);check(ready(s,h,bull,1260,e)); // before pivot ignored
 h.ObserveIndMitigation(!bull,1100,1320);check(ready(s,h,bull,1260,e)); // future observation ignored
 CTradeRejectionHistory dirty;add(dirty,bull,1200,1000);dirty.ObserveIndMitigation(!bull,1100,1140);
 s=initial();check(!ready(s,dirty,bull,1260,e));check(s.indGuardActive);
 check(!ready(s,dirty,bull,1290,e));
 add(dirty,bull,1320,1260);check(ready(s,dirty,bull,1380,e));
 check(e.time==1200 && e.originTime==1000); // ordinary branch retains old SL
 check(CMarcoOpposingEntryWait::EntryAvailable(s,e)==1380);
 check(CMarcoOpposingEntryWait::EntryBar(s,e)==1320);
 check(!ready(s,dirty,bull,1440,e));check(!s.indGuardActive && s.waiting && s.required);
 // A failed attempt may start again; no permanent retired/consumed flag.
 add(dirty,bull,1500,1460);check(ready(s,dirty,bull,1560,e));
 // A second mitigating leg extends the guard, rather than releasing it.
 s=initial();CTradeRejectionHistory repeated;add(repeated,bull,1200,1000);
 repeated.ObserveIndMitigation(!bull,1100,1140);check(!ready(s,repeated,bull,1260,e));
 add(repeated,bull,1320,1260);repeated.ObserveIndMitigation(!bull,1300,1320);
 check(!ready(s,repeated,bull,1380,e));check(s.indGuardCursor.time==1320);
 add(repeated,bull,1440,1380);check(ready(s,repeated,bull,1500,e));
 // An overlapping origin is not another independent confirmation.
 s=initial();check(!ready(s,repeated,bull,1260,e));
 CTradeRejectionHistory overlap;add(overlap,bull,1200,1000);overlap.ObserveIndMitigation(!bull,1100,1140);
 s=initial();check(!ready(s,overlap,bull,1260,e));add(overlap,bull,1320,1200);
 check(!ready(s,overlap,bull,1380,e));
 // Exact opposite event must be renamed; entry uses renaming availability.
 CTradeRejectionHistory sweep;add(sweep,bull,1200,1000);sweep.ObserveIndMitigation(!bull,1100,1140);
 s=initial();check(!ready(s,sweep,bull,1260,e));add(sweep,!bull,1320,1260);
 check(!ready(s,sweep,bull,1380,e));check(s.indGuardOpposite==1320);
 add(sweep,bull,1440,1380,bull?102:108);
 sweep.Observe(bull?"BSL-Swept":"SSL-Swept",1320,1500,1260,105,105);
 check(!ready(s,sweep,bull,1499,e));check(ready(s,sweep,bull,1500,e));
 check(s.indGuardSweep && e.time==1440 && e.originTime==1380);
 check(CMarcoOpposingEntryWait::EntryAvailable(s,e)==1500);
 check(CMarcoOpposingEntryWait::ConfirmationTF(s)==1);
 // An unconverted opposite event followed by another structure cancels attempt.
 CTradeRejectionHistory failed;add(failed,bull,1200,1000);failed.ObserveIndMitigation(!bull,1100,1140);
 s=initial();check(!ready(s,failed,bull,1260,e));add(failed,!bull,1320,1260);
 check(!ready(s,failed,bull,1380,e));add(failed,!bull,1440,1380);
 check(!ready(s,failed,bull,1500,e));check(!s.indGuardActive && s.since==1500);
 // Both members of the original HTF -> M1 pair are checked on their own TF.
 for(int contaminated=0;contaminated<2;contaminated++){
  CTradeRejectionHistory ht,m1;s=initial();s.momentumCount=4;s.momentumTF=3;
  ht.Observe(bull?"BL-CHoCH":"BR-CHoCH",1080,1260,1000,105,105);
  if(contaminated==0)ht.ObserveIndMitigation(!bull,1140,1260);
  check(!CMarcoOpposingEntryWait::Ready(s,m1,ht,3,bull,1260,100,110,0,e));
  add(m1,bull,1380,1260);if(contaminated==1)m1.ObserveIndMitigation(!bull,1320,1380);
  check(!CMarcoOpposingEntryWait::Ready(s,m1,ht,3,bull,1440,100,110,0,e));check(s.indGuardActive);
  add(m1,bull,1500,1440);check(CMarcoOpposingEntryWait::Ready(s,m1,ht,3,bull,1560,100,110,0,e));
  check(e.time==1080 && CMarcoOpposingEntryWait::ConfirmationTF(s)==3);
 }
}
template<class E> void engine(bool bull){
 E e;e.m_htf_lbs[0].isBullish=bull;e.m_htf_lbs[0].setupTouchTime=900;e.m_htf_lbs[0].setupTouchSampleTime=900;
 e.m_htf_lbs[0].opposingWait=initial();e.m_last_entry_bar=1200;
 Point pt{1000,105};Pivot pivot{!bull,&pt,"locked"};e.zz.pivots.v.push_back(&pivot);
 add(e.context.rawExitHistory,bull,1200,1000);e.context.rawExitHistory.ObserveIndMitigation(!bull,1100,1140);
 SRejectionEvent event;check(!e.ResolveOpposingEntry(0,1260,105,event));
 add(e.context.rawExitHistory,bull,1320,1260);e.m_last_entry_bar=1320;
 check(e.ResolveOpposingEntry(0,1380,105,event));check(event.originTime==1000);
 e.m_htf_lbs[0].sourceActive=false;check(!e.ResolveOpposingEntry(0,1380,105,event));
 e.m_htf_lbs[0].sourceActive=true;e.m_htf_lbs[0].isMitigated=true;check(!e.ResolveOpposingEntry(0,1380,105,event));
 check(e.m_htf_lbs[0].touchCount==0);
}
template<class E> void sweepEngine(bool bull){
 E e;e.m_tradeTF=3;e.m_htf_lbs[0].isBullish=bull;e.m_htf_lbs[0].setupTouchTime=900;e.m_htf_lbs[0].setupTouchSampleTime=900;
 auto &s=e.m_htf_lbs[0].opposingWait;s=initial();s.momentumCount=4;s.momentumTF=3;
 e.m_htfRawExit.Observe(bull?"BL-CHoCH":"BR-CHoCH",1080,1260,1000,105,105);
 e.m_htfRawExit.ObserveIndMitigation(!bull,1140,1260);
 Point oldpt{1000,105};Pivot oldpivot{!bull,&oldpt,"locked"};e.setupZZ.pivots.v.push_back(&oldpivot);
 SRejectionEvent event;e.m_last_entry_bar=1200;check(!e.ResolveOpposingEntry(0,1260,105,event));
 add(e.context.rawExitHistory,bull,1380,1260);e.m_last_entry_bar=1380;check(!e.ResolveOpposingEntry(0,1440,105,event));
 add(e.context.rawExitHistory,!bull,1500,1440);e.m_last_entry_bar=1500;check(!e.ResolveOpposingEntry(0,1560,105,event));
 add(e.context.rawExitHistory,bull,1620,1560,bull?98:112);
 e.context.rawExitHistory.Observe(bull?"BSL-Swept":"SSL-Swept",1500,1680,1440,105,105);
 Point pt{1560,bull?98.:112.};Pivot pivot{!bull,&pt,"locked"};e.zz.pivots.v.push_back(&pivot);e.m_last_entry_bar=1620;
 check(e.ResolveOpposingEntry(0,1680,105,event));check(event.originTime==1560 && event.originPrice==pt.price);
 check(e.MomentumZigZag(s)==e.zzEntry);check(CMarcoOpposingEntryWait::EntryAvailable(s,event)==1680);
 check(e.m_htf_lbs[0].touchCount==0);
}
void captureCases(){
 for(int mode=0;mode<6;mode++){
  CMarketStructure ms;CLiquidityBlockLogic lbs;CInducementLogic ind;CInducementZone zone;CTradeRejectionHistory h;
  if(mode==1)zone.qualifiedTime=1140; // retroactive IND
  if(mode==2)zone.isInducement=false;
  if(mode==3)zone.isMitigated=false;
  if(mode==4)zone.qualifiedTime=0;
  if(mode==5)zone.qualifiedTime=1100; // known at open before mitigating candle
  ind.m_zones.v.push_back(&zone);CMarcoRawExitHistory::Capture(&ms,&lbs,1140,h,&ind);
  add(h,true,1200,1000);SRejectionEvent event;check(h.Latest(1260,event));
  check(h.MitigatedOppositeInd(event,true)==(mode==0 || mode==5));
  CMarcoRawExitHistory::Capture(&ms,&lbs,1800,h,&ind);check(h.MitigatedOppositeInd(event,true)==(mode==0 || mode==5));
  h.Reset();check(!h.MitigatedOppositeInd(event,true));
 }
}

void gapCases(bool bull){
 // US30 chronology, mirrored for SELL; same-TF and HTF/entry-TF histories.
 const int first=6*3600+25*60,close=first+60,mit=6*3600+28*60;
 const int second=6*3600+30*60,entry=second+60;
 for(int tf:{1,3})for(int source:{0,1})for(int mode=0;mode<4;mode++){
  CTradeRejectionHistory ht,m1;auto s=initial();s.momentumCount=4;s.momentumTF=tf;
  CTradeRejectionHistory &selected=tf==1?m1:ht;
  selected.Observe(bull?"BL-CHoCH":"BR-CHoCH",first,close,6*3600+15*60,105,105);
  SRejectionEvent e;check(!CMarcoOpposingEntryWait::Ready(s,m1,selected,tf,bull,close,100,110,0,e));
  add(m1,bull,second,mit+60);
  CTradeRejectionHistory &history=source==0?selected:m1;
  history.ObserveIndMitigation(mode==1?bull:!bull,mode==2?6*3600:mit,mode==3?entry+60:mit+60);
  check(CMarcoOpposingEntryWait::Ready(s,m1,selected,tf,bull,entry,100,110,0,e)==(mode!=0));
  check(s.indGuardActive==(mode==0));
  if(mode!=0)continue;
  // Next opposing event must actually convert; its old label cannot release.
  add(m1,!bull,7*3600+6*60,second+120);
  check(!CMarcoOpposingEntryWait::Ready(s,m1,selected,tf,bull,7*3600+7*60,100,110,0,e));
  add(m1,bull,7*3600+53*60,7*3600+8*60,104);
  check(!CMarcoOpposingEntryWait::Ready(s,m1,selected,tf,bull,7*3600+54*60-1,100,110,0,e));
  m1.Observe(bull?"BSL-Swept":"SSL-Swept",7*3600+6*60,7*3600+54*60,second+120,105,105);
  check(CMarcoOpposingEntryWait::Ready(s,m1,selected,tf,bull,7*3600+54*60,100,110,0,e));
  check(s.indGuardSweep && e.originTime==7*3600+8*60);
 }
 // A later clean confirmation may release, but an intervening mitigation may not.
 for(bool contaminated:{false,true}){
  CTradeRejectionHistory h;auto s=initial();SRejectionEvent e;
  add(h,bull,1200,1000);h.ObserveIndMitigation(!bull,1100,1140);
  check(!ready(s,h,bull,1260,e));
  add(h,bull,1500,1440);
  if(contaminated)h.ObserveIndMitigation(!bull,1320,1380);
  check(ready(s,h,bull,1560,e)==!contaminated);
  if(contaminated){check(s.indGuardCursor.time==1500);add(h,bull,1620,1560);check(ready(s,h,bull,1680,e));}
 }
 // Nearby-IND two-structure route also covers the inter-confirmation gap.
 CTradeRejectionHistory h;auto s=initial();s.nearbyArmed=true;s.nearbyMitigated=900;
 add(h,bull,1200,1000);add(h,bull,1500,1440);h.ObserveIndMitigation(!bull,1320,1380);
 SRejectionEvent e;check(!CMarcoNearbyIndWait::Ready(s,h,h,1,bull,1560,e));check(s.indGuardActive);
}

int main(){captureCases();for(bool bull:{false,true}){gapCases(bull);policy(bull);engine<LiveWait>(bull);engine<BacktestWait>(bull);sweepEngine<LiveWait>(bull);sweepEngine<BacktestWait>(bull);}std::cout<<checks<<" IND confirmation guard assertions passed\n";}
''')
with tempfile.TemporaryDirectory(prefix='ind_confirmation_guard_') as tmp:
 cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe';cpp.write_text('\n'.join(parts),encoding='utf-8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
