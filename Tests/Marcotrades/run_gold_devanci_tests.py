"""Compile and execute the actual isolated IND adapter with deterministic candles/zones.
No terminal orders, chart attachments or market data changes.
"""
from pathlib import Path
import os,re,shutil,subprocess,tempfile
root=Path(os.environ.get('GOLD_DEVANCI_TEST_ROOT',str(Path(__file__).resolve().parents[2])))
inc=root/'Include/Custom/Marcotrades'
engine=(inc/'gold_deVanci_backtest.mqh').read_text(encoding='utf-8-sig')
original=(inc/'marco_backtest.mqh').read_text(encoding='utf-8-sig')
policy=(inc/'gold_deVanci_entry.mqh').read_text(encoding='utf-8-sig')
def method(text,name):
 m=re.search(r'^   [A-Za-z_]\w*[ \t*]+'+name+r'\s*\(',text,re.M)
 assert m,name
 start=m.start(); brace=text.index('{',m.end()); end=brace+1; depth=1
 while depth:
  depth+=(text[end]=='{')-(text[end]=='}');end+=1
 return text[start:end]
# Whole production methods for finance, management, and guards must remain identical.
preserved=['GetPipSize','FindOpposingIND_TP','FindOpposingLB_TP','FindFallback_TP',
 'OpposingExitHistory','ObserveOpposingSequence','FailedMomentumEntry','CaptureRejectionContext',
 'CaptureEntryMomentum','EnsureMomentumContexts','MomentumReady','CheckChochRejection','BlockM1OpposingLeg',
 'IsLegComingFromOppositeLB','SkipOpposingLBPivot','SkipOpposingLBEntryPrice','SkipIndPivot','SkipIndEntryPrice',
 'SyncGlobalTrades']
# The LB-touch-only nearby-IND exception does not apply to Gold's direct
# IND-mitigation entry source. Compare the ordinary (unarmed) branches exactly.
def without_nearby(text):
 text=re.sub(r'^.*if\(state.nearbyMitigated>0\) return true;\n','',text,flags=re.M)
 text=re.sub(r'^.*if\(state.nearbyArmed\) return CMarcoNearbyIndWait::Ready.*\n','',text,flags=re.M)
 text=text.replace('EntryUnavailable(k)','CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)')
 text=text.replace('(!m_htf_lbs[k].sourceActive && !NearbyPending(k))','!m_htf_lbs[k].sourceActive')
 return ''.join(text.split())
for name in preserved:
 actual=method(engine,name)
 if name in ('CaptureEntryMomentum','CheckChochRejection','BlockM1OpposingLeg'):
  expected_return='true' if name=='CaptureEntryMomentum' else 'false'
  guard='      if(m_htf_lbs[k].indEntry) return '+expected_return+';'
  assert guard in actual,name
  actual=re.sub(r'^      if\(m_htf_lbs\[k\].indEntry\) return (true|false);[^\n]*\n','',actual,flags=re.M)
 assert without_nearby(actual)==without_nearby(method(original,name)),name
assert 'if(m_htf_lbs[k].indEntry) return;' in method(engine,'ObserveOpposingEntry')
assert 'if(!m_htf_lbs[k].indEntry && !reversalEntry && IsLegComingFromOppositeLB' in engine
# Original SL choices and all downstream sizing/TP/execution remain unchanged.
a='            double stopBuffer=0.0;'; b='            if(CTradeRejection::InvalidSL'
original_stop=original[original.index(a):original.index(b)]
new_stop=engine[engine.index(a):engine.index(b)]
legacy=new_stop.split('            else\n              {',1)[1].rsplit('              }',1)[0]
for decl in ['double stopBuffer=0.0;','double slReference = isBull ? zLow : zHigh;','double slPx = 0.0;']:
 original_stop=original_stop.replace(decl,'')
assert ''.join(legacy.split())==''.join(original_stop.split()),'Existing SL behavior changed'
a='            if(CTradeRejection::InvalidSL';b='            PrintFormat("[ENTRY REJECTION AUDIT v2]'
new_tail=engine[engine.index(a):engine.index(b)].split('            if(m_slLocation==SL_LOCATION_ENTRY_CANDLE_HL)',1)[0]
# Gold's event exits and validated reversals are exercised by run_gold_ind_exit_tests.py.
base=(root/'Indicators/Custom/Marcotrades/marco_backtest_trades.mq5').read_text(encoding='utf-8-sig')
new=(root/'Indicators/Custom/Marcotrades/gold_deVanci_trades.mq5').read_text(encoding='utf-8-sig')
def inputs(x):return re.findall(r'^input\s+(?!group)([^;]+);',x,re.M)
assert [' '.join(x.split('=',1)[0].split()) for x in inputs(base) if not any(name in x for name in ('InpWaitForOutermostLBTouch','InpProximityMode','InpProximityPercent','InpClusterToleranceMode','InpClusterTolerancePercent'))]==[' '.join(x.split('=',1)[0].split()) for x in inputs(new) if not any(name in x for name in ('InpSweepAlternatingPatternWait','InpIndMitigationMode','InpAlwaysWaitIndMitigatingStructure','InpActiveIndEntryOverride','InpActiveIndBlockade','When1Rdrops','InpEnableSLSweptEntries','InpEnableSLSweptExits','InpSLSweptEntryGuardrails','InpSLSweptExitGuardrails','InpGuardIndMinTouches','InpSLSweptActiveIndConfirmation','InpProximityMode','InpProximityPercent','InpClusterToleranceMode','InpClusterTolerancePercent'))],'Input names/types drifted'
assert re.search(r'^input bool InpEnableSLSweptEntries = true;',new,re.M)
assert 'instance.m_enableSLSweptEntries=InpEnableSLSweptEntries;' in new
assert re.search(r'^input bool InpEnableSLSweptExits = true;',new,re.M)
assert 'instance.m_enableSLSweptExits=InpEnableSLSweptExits;' in new
assert 'gold_deVanci_backtest.mqh' in new and 'marco_backtest.mqh>' not in new
assert 'GoldDeVanciIndTradeCache3|' in new and 'GoldDeVanciIndicatorCache' in new
mock=r"""
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cfloat>
#include <iostream>
#include <string>
#include <vector>
using string=std::string;using datetime=long long;
enum {TIME_DATE=1,TIME_SECONDS=2,LB_TRIGGER_BL_IND=1,LB_TRIGGER_BR_IND=2};
template<class T>auto MathAbs(T x){return std::abs(x);}
template<class T>auto MathMin(T a,T b){return std::min(a,b);}
template<class T>auto MathMax(T a,T b){return std::max(a,b);}
string IntegerToString(long long x){return std::to_string(x);}
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed line "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
template<class T>int ArraySize(const std::vector<T>&v){return (int)v.size();}
template<class T>void ArrayResize(std::vector<T>&v,int n){v.resize(n);}
template<class T>void ZeroMemory(T &v){v=T{};}
template<class...T>void PrintFormat(T...){}
int PeriodSeconds(int tf){return tf*60;}
bool MathIsValidNumber(double p){return std::isfinite(p);}
string EnumToString(int tf){return std::to_string(tf);}
string TimeToString(datetime t,int flags){return std::to_string(t);}
int StringFind(const string&s,const string&part){auto p=s.find(part);return p==string::npos?-1:(int)p;}
struct Wait {bool waiting=false;datetime rejectedPivot=0,rejectedAvailable=0;};
struct OppWait {bool required=false;};
struct SMarcoPivotEntry {datetime pivot=0,confirmed=0;double level=0;bool nextOpen=false;};
struct SMarcoPivotWatch {datetime pivot=0,confirmed=0;double price=0;bool invalid=false;};
struct SBacktestHTFLB {
 bool indEntry=false,isBullish=false,sourceActive=false,isMitigated=false;
 string id,nomenclature;int triggerType=0,touchCount=0;
 double zoneLow=0,zoneHigh=0,m1PivotPrice=0;
 datetime indMitigatingStructure=0,indAttemptPivot=0;
 datetime createdTime=0,inducementOriginTime=0,indQualified=0,confirmedTime=0,entryTriggerTime=0,indAvailable=0;
 datetime setupTouchTime=0,setupTouchSampleTime=0,m1TouchTime=0,rejectionTouchTime=0,rejectionHTFTouchTime=0;
 datetime mitigationTime=0,m1PivotTime=0,m1ConfirmTime=0,opposingRejectedAt=0;
 Wait indWait,opposingLBWait;OppWait opposingWait;SMarcoPivotEntry pivotEntry;SMarcoPivotWatch pivotWatch;
};
struct CInducementZone {
 string id;bool isBullish=true,isInducement=false,structureRejected=false,isMitigated=false;
 datetime qualifiedTime=0,mitigationTime=0,createdTime=0;double zoneLow=0,zoneHigh=0;
};
template<class T>struct ObjArray {
 std::vector<T*> data;int Total(){return (int)data.size();}T* At(int i){return data.at(i);}
};
struct Ind {ObjArray<CInducementZone> m_zones;};
struct MS {datetime protected_level_time=0;int trend=0;string tf_str(){return "2m";}};
struct ZigZag;
struct Sim {Ind* indHtf;MS* msHtf;ZigZag* zzHtf=nullptr;std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh;};
struct Endpoint {datetime time;double price;};
struct Pivot {Endpoint* end;bool isHigh;string ln;Endpoint* start=nullptr;};
struct ZigZag {ObjArray<Pivot> pivots;Pivot* projection=nullptr;};
struct Confirmation {datetime pivotTime,availableTime;double price;bool isHigh;};
struct Context {struct{double lastLow=0,lastHigh=0;}indEntry;};
struct CMarcoIndEntryFilter {static void Reset(Wait&w){w=Wait{};}};
struct CMarcoOpposingLBEntryFilter {static void Reset(Wait&w){w=Wait{};}};
struct CMarcoPivotEntry {static bool enabled;static bool Enabled(){return enabled;}};
bool CMarcoPivotEntry::enabled=true;
struct CTradeRejection {
 static bool Used(int count,bool retired){return count>0||retired;}
 static bool BoundaryBroken(bool bull,double low,double high,double zl,double zh,double b){return bull?low<zl-b:high>zh+b;}
 static void Retire(int&count,bool&retired,datetime&time,datetime now){count=1;retired=true;time=now;}
};
"""
names=['IndSessionReady','ObserveEntryClusters','EntryLow','EntryHigh','IndPivotReady','LastIndInStack','GoldStructureScanStart','MitigatingLegFromOpposingInd','RegisterIndMitigations','FindCachedLB','SetupTouched',
 'DiscardPivotEntry','ObservePivotEntryRange','GetLatestEntryPivot','GetM1EntryPivot','GetSetupIndWaitPivot']
methods='\n'.join(method(engine,n) for n in names)
# MQL pointers use dot member syntax; C++ adapter uses arrows without changing conditions.
methods=methods.replace('m_sim.goldGuardIndHtf.','m_sim.indHtf.') # Zone fixtures model the guard history.
for obj in ['m_sim','indHtf','msHtf','src','zz','zzEntry','pv','current','first','end','m1LBContext','setup','origin','opposite','start']:
 methods=re.sub(r'\b'+obj+r'\.',obj+'->',methods)
harness=r"""
struct CLiquidityBlockLogic {};
class Harness {
public:
 CMarcoLBEntryClusters s_clusters;
 Sim* m_sim=nullptr;string m_symbol="X";int m_tradeTF=2,m_htf_lb_count=0;
 std::vector<SBacktestHTFLB>m_htf_lbs;
 std::vector<Confirmation>m_m1PivotConfirmations,m_pivotConfirmations;
 ZigZag* zzEntry=nullptr;Context* m1LBContext=nullptr;
 bool m_activeIndEntryOverride=false;
 bool allowGuard=true,opposingLeg=false;
 bool IndEntryReady(int,datetime,double,datetime,datetime){return allowGuard;}
 bool SkipIndPivot(int,datetime,double,datetime){return false;}
 bool BlockM1OpposingLeg(int,datetime){return opposingLeg;}
 bool CheckIndWaitBoundary(int,datetime,double,double){return false;}
"""
tests=r"""
};
int main(){
 // Real Gold wrapper/registration: accept the mitigation candle's confirmed
 // extreme, but never execute before the setup candle or pivot is confirmed.
 for(bool bull:{false,true})for(int tf:{1,3,5}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=tf;
  const datetime mitigation=1795394400LL; // 2026.11.23 00:40
  const datetime armed=mitigation+60*tf;
  const datetime confirmed=mitigation+120;
  const datetime now=std::max(armed,confirmed);
  double exterior=bull?3568.090:3573.177;
  CInducementZone setup{"mitigation-candle",bull,true,false,true,mitigation-1560,mitigation,mitigation-5220,3568.217,3573.050};
  ind.m_zones.data={&setup};
  h.RegisterIndMitigations(armed-1);CHECK(h.m_htf_lb_count==0);
  h.RegisterIndMitigations(armed);CHECK(h.m_htf_lb_count==1);
  CHECK(h.m_htf_lbs[0].entryTriggerTime==mitigation&&h.m_htf_lbs[0].indAvailable==armed);
  CHECK(!h.IndPivotReady(0,mitigation,exterior,confirmed,armed-1));
  CHECK(!h.IndPivotReady(0,mitigation,exterior,confirmed,confirmed-1));
  CHECK(h.IndPivotReady(0,mitigation,exterior,confirmed,now));
  CHECK(!h.IndPivotReady(0,mitigation-60,exterior,confirmed,now));
  CHECK(!h.IndPivotReady(0,mitigation,3570.0,confirmed,now));
  CHECK(!h.IndPivotReady(0,mitigation,bull?3568.217:3573.050,confirmed,now));
  CHECK(!h.IndPivotReady(0,mitigation,exterior,now+1,now));
  CHECK(h.IndPivotReady(0,armed+60,exterior,armed+120,armed+120));
  // Actual entry-day and cluster gates: zone origin is yesterday; mitigation
  // is today. The former origin-date policy silently rejected this screenshot.
  CHECK(h.m_htf_lbs[0].createdTime < CMarcoLBEntryClusters::Day(now));
  CHECK(!h.IndSessionReady(0,armed-1));CHECK(h.IndSessionReady(0,now));
  CHECK(!h.IndSessionReady(0,CMarcoLBEntryClusters::Day(now)+86400));
  h.ObserveEntryClusters(now,nullptr,1);
  CHECK(h.s_clusters.Eligible("X",tf,h.m_htf_lbs[0].id,now));
  string blockedBy;datetime used=0;
  CHECK(!h.s_clusters.Blocked("X",tf,h.m_htf_lbs[0].id,now,blockedBy,used));
  CHECK(h.s_clusters.Consume("X",tf,h.m_htf_lbs[0].id,now));
  CHECK(h.s_clusters.Blocked("X",tf,h.m_htf_lbs[0].id,now,blockedBy,used));
  h.s_clusters.Clear();
  h.ObserveEntryClusters(CMarcoLBEntryClusters::Day(now)+86400,nullptr,1);
  CHECK(h.s_clusters.nodes.empty()); // No stale signal recreated tomorrow.
  // Actual latest-pivot and M1 routes must use the same corrected boundary.
  ZigZag zz;Endpoint end{mitigation,exterior};Pivot pv{&end,!bull,"ZZ_1"};
  zz.pivots.data={&pv};h.zzEntry=&zz;
  h.m_m1PivotConfirmations={{mitigation,confirmed,exterior,!bull}};
  h.m_pivotConfirmations=h.m_m1PivotConfirmations;
  datetime pt=0,ct=0;double px=0;
  CHECK(h.GetLatestEntryPivot(0,now,&zz,true,pt,px,ct));CHECK(pt==mitigation&&ct==confirmed&&px==exterior);
  CHECK(h.GetLatestEntryPivot(0,now,&zz,false,pt,px,ct));
  CHECK(h.GetM1EntryPivot(0,now,pt,px,ct));
  h.allowGuard=false;CHECK(!h.GetLatestEntryPivot(0,now,&zz,true,pt,px,ct));h.allowGuard=true;
  h.opposingLeg=true;CHECK(!h.GetM1EntryPivot(0,now,pt,px,ct));h.opposingLeg=false;
  zz.projection=&pv;CHECK(!h.GetLatestEntryPivot(0,now,&zz,true,pt,px,ct));zz.projection=nullptr;
  h.m_htf_lbs[0].pivotWatch.invalid=false;
  h.m_htf_lbs[0].pivotWatch={mitigation,confirmed,exterior,false};
  CHECK(!h.ObservePivotEntryRange(0,now,bull?exterior-.001:3570,bull?3570:exterior+.001));
  CHECK(h.m_htf_lbs[0].sourceActive&&!h.m_htf_lbs[0].isMitigated);
  CHECK(!h.GetLatestEntryPivot(0,now+60,&zz,true,pt,px,ct));
 }
 for(bool high:{false,true}){
  Harness h;ZigZag zz;
  Endpoint start{100,high?80.:120.},end{200,high?120.:80.};Pivot pv{&end,high,"ZZ_1",&start};
  Endpoint laterStart{250,100},laterEnd{300,high?121.:79.};Pivot later{&laterEnd,high,"ZZ_2",&laterStart};
  zz.pivots.data={&pv,&later};
  CHECK(h.GoldStructureScanStart(high,200,&zz)==100); // Exact structural pivot, not newest pivot.
  CHECK(h.GoldStructureScanStart(!high,200,&zz)==200); // Wrong side cannot extend the window.
  CHECK(h.GoldStructureScanStart(high,199,&zz)==199); // No fabricated leg if pivot is missing.
  CHECK(h.GoldStructureScanStart(high,200,nullptr)==200);
  zz.projection=&pv;CHECK(h.GoldStructureScanStart(high,200,&zz)==200);zz.projection=nullptr;
  pv.ln="ZZ_Proj_1";CHECK(h.GoldStructureScanStart(high,200,&zz)==200);pv.ln="ZZ_1";
  start.time=201;CHECK(h.GoldStructureScanStart(high,200,&zz)==200);start.time=0;
  CHECK(h.GoldStructureScanStart(high,200,&zz)==200);start.time=100;
  datetime scan=h.GoldStructureScanStart(high,200,&zz);
  CHECK(CGoldDeVanciEntry::ProtectedMitigationLinked(high,400,scan,!high,true,false,true,90,150));
  CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(high,400,scan,!high,true,false,true,90,99));
  CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(high,400,scan,!high,false,false,true,90,150));
 }


 // A broken mitigation-candle pivot invalidates only that candidate.
 // Structure-window expiry is exercised separately with frozen event history.
 {
  const datetime day=1795564800LL,mitigation=day+20*3600+7*60,armed=mitigation+60;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_tradeTF=1;h.m_sim=&sim;
  CInducementZone zone{"nov25",false,true,false,true,mitigation-600,mitigation,mitigation-2700,3550.930,3555.238};
  ind.m_zones.data={&zone};h.RegisterIndMitigations(armed);
  ZigZag zz;h.zzEntry=&zz;Endpoint endpoint{mitigation,3565.428};Pivot pv{&endpoint,true,"ZZ_1"};zz.pivots.data={&pv};
  h.m_m1PivotConfirmations={{mitigation,armed+60,3565.428,true}};
  datetime pt=0,ct=0;double price=0;
  CHECK(h.GetLatestEntryPivot(0,armed+60,&zz,true,pt,price,ct));
  CHECK(!h.ObservePivotEntryRange(0,armed+300,3560,3569.752));
  CHECK(!h.m_htf_lbs[0].isMitigated);
  endpoint={armed+300,3569.752};h.m_m1PivotConfirmations={{endpoint.time,armed+420,endpoint.price,true}};
  CHECK(h.GetLatestEntryPivot(0,armed+420,&zz,true,pt,price,ct));
  CHECK(h.SetupTouched(0,armed+420));
  endpoint={armed+480,3576.625};h.m_m1PivotConfirmations={{endpoint.time,armed+600,endpoint.price,true}};
  CHECK(h.GetLatestEntryPivot(0,armed+600,&zz,true,pt,price,ct));
  h.RegisterIndMitigations(armed+600);CHECK(h.m_htf_lb_count==1&&!h.m_htf_lbs[0].isMitigated);
 }
 for(int tf:{1,2,3,4,5,10,12,15})for(bool bull:{false,true}){
  datetime mitigation=10000,armed=mitigation+tf*60;
  CHECK(CGoldDeVanciEntry::MitigationReady(true,false,true,mitigation,mitigation,tf*60,armed));
  CHECK(!CGoldDeVanciEntry::MitigationReady(true,false,true,mitigation,mitigation,tf*60,armed-1));
  CHECK(!CGoldDeVanciEntry::MitigationReady(false,false,true,mitigation,mitigation,tf*60,armed));
  CHECK(!CGoldDeVanciEntry::MitigationReady(true,true,true,mitigation,mitigation,tf*60,armed));
  CHECK(!CGoldDeVanciEntry::MitigationReady(true,false,false,mitigation,mitigation,tf*60,armed));
  CHECK(!CGoldDeVanciEntry::MitigationReady(true,false,true,mitigation+1,mitigation,tf*60,armed));
  CHECK(!CGoldDeVanciEntry::MitigationReady(true,false,true,0,mitigation,tf*60,armed));
  double exterior=bull?89:111;
  CHECK(CGoldDeVanciEntry::PivotReady(bull,!bull,armed,armed,exterior,armed+120,armed+120,90,110));
  CHECK(!CGoldDeVanciEntry::PivotReady(bull,!bull,armed,armed-1,exterior,armed+120,armed+120,90,110));
  CHECK(!CGoldDeVanciEntry::PivotReady(bull,!bull,armed,armed,exterior,armed+120,armed+119,90,110));
  CHECK(!CGoldDeVanciEntry::PivotReady(bull,bull,armed,armed,exterior,armed+120,armed+120,90,110));
  CHECK(!CGoldDeVanciEntry::PivotReady(bull,!bull,armed,armed,100,armed+120,armed+120,90,110));
  CHECK(!CGoldDeVanciEntry::PivotReady(bull,!bull,armed,armed,bull?90:110,armed+120,armed+120,90,110));
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_tradeTF=tf;h.m_sim=&sim;
  CInducementZone zone{"zone",bull,true,false,false,mitigation-60,mitigation,9000,90,110};
  ind.m_zones.data={&zone};
  h.RegisterIndMitigations(armed);CHECK(h.m_htf_lb_count==0); // Touch only is not mitigation.
  zone.isMitigated=true;
  h.RegisterIndMitigations(armed-1);CHECK(h.m_htf_lb_count==0);
  h.RegisterIndMitigations(armed);CHECK(h.m_htf_lb_count==1);
  CHECK(h.m_htf_lbs[0].indAvailable==armed&&h.m_htf_lbs[0].id=="IND_ENTRY_zone");
  CHECK(!h.SetupTouched(0,armed-1)&&h.SetupTouched(0,armed));
  CHECK(h.m_htf_lbs[0].entryTriggerTime==mitigation&&!h.m_htf_lbs[0].isMitigated);
  zone.zoneLow=1;zone.zoneHigh=200;
  h.RegisterIndMitigations(armed+600);CHECK(h.m_htf_lb_count==1);
  CHECK(h.m_htf_lbs[0].zoneLow==90&&h.m_htf_lbs[0].zoneHigh==110);
  CInducementZone invalid=zone;invalid.id="late";invalid.qualifiedTime=mitigation+1;
  ind.m_zones.data.push_back(&invalid);h.RegisterIndMitigations(armed+600);CHECK(h.m_htf_lb_count==1);
  // Pre-mitigation/interior pivots are not the confirmation being protected.
  h.m_htf_lbs[0].pivotWatch={mitigation-60,armed,exterior,false};
  CHECK(!h.ObservePivotEntryRange(0,armed,exterior-1,exterior+1));
  CHECK(!h.m_htf_lbs[0].isMitigated);
  h.m_htf_lbs[0].pivotWatch={armed,armed+60,100,false};
  CHECK(!h.ObservePivotEntryRange(0,armed+60,99,101));
  CHECK(!h.m_htf_lbs[0].isMitigated);h.m_htf_lbs[0].pivotWatch={};
  // Execute actual production pivot selectors against known/unknown/replaced endpoints.
  ZigZag zz;h.zzEntry=&zz;Endpoint endpoint{armed,exterior};Pivot pv{&endpoint,!bull,"ZZ_1"};
  zz.pivots.data={&pv};h.m_m1PivotConfirmations={{armed,armed+120,exterior,!bull}};
  h.m_pivotConfirmations=h.m_m1PivotConfirmations;
  datetime pt=0,ct=0;double price=0;CMarcoPivotEntry::enabled=true;
  CHECK(!h.GetLatestEntryPivot(0,armed+119,&zz,true,pt,price,ct));
  CHECK(h.GetLatestEntryPivot(0,armed+120,&zz,true,pt,price,ct));
  CHECK(pt==armed&&ct==armed+120&&price==exterior);
  // Mitigated IND boundary is allowed; subsequent pivot-extreme break invalidates the pivot.
  CHECK(!h.ObservePivotEntryRange(0,armed+120,exterior,exterior));
  CHECK(!h.m_htf_lbs[0].isMitigated&&!h.m_htf_lbs[0].pivotWatch.invalid);
  CHECK(!h.ObservePivotEntryRange(0,armed+121,exterior-1,exterior+1));
  CHECK(h.m_htf_lbs[0].pivotWatch.invalid&&!h.m_htf_lbs[0].isMitigated);
  CHECK(h.m_htf_lbs[0].sourceActive&&h.m_htf_lbs[0].touchCount==0);
  CHECK(!h.GetLatestEntryPivot(0,armed+122,&zz,true,pt,price,ct));
  // A later endpoint is eligible while the structure window remains open.
  endpoint.time=armed+180;endpoint.price=exterior;
  h.m_m1PivotConfirmations={{armed+180,armed+240,exterior,!bull}};
  h.allowGuard=false;CHECK(!h.GetLatestEntryPivot(0,armed+240,&zz,true,pt,price,ct));
  h.allowGuard=true;CHECK(h.GetLatestEntryPivot(0,armed+240,&zz,true,pt,price,ct));
  h.RegisterIndMitigations(armed+240);CHECK(h.m_htf_lb_count==1);
  CHECK(!h.m_htf_lbs[0].isMitigated&&h.SetupTouched(0,armed+240));
  CHECK(h.GetM1EntryPivot(0,armed+240,pt,price,ct));
  h.m_pivotConfirmations=h.m_m1PivotConfirmations;
  CHECK(h.GetSetupIndWaitPivot(0,armed+240,&zz,pt,price,ct));
  // Independent fresh setup for the remaining selector checks.
  h.m_htf_lbs[0].isMitigated=false;h.m_htf_lbs[0].touchCount=0;
  h.m_htf_lbs[0].sourceActive=true;h.m_htf_lbs[0].pivotWatch={};
  CHECK(h.GetLatestEntryPivot(0,armed+240,&zz,true,pt,price,ct));
  zz.projection=&pv;CHECK(!h.GetLatestEntryPivot(0,armed+240,&zz,true,pt,price,ct));zz.projection=nullptr;
  h.m_htf_lbs[0].pivotWatch={};
  endpoint.time=mitigation-60;h.m_m1PivotConfirmations={{mitigation-60,armed+300,exterior,!bull}};
  CHECK(!h.GetLatestEntryPivot(0,armed+300,&zz,true,pt,price,ct)); // Old pivot confirmed late.
  endpoint.time=armed+300;endpoint.price=100;h.m_m1PivotConfirmations={{armed+300,armed+360,100,!bull}};
  CHECK(!h.GetLatestEntryPivot(0,armed+360,&zz,true,pt,price,ct)); // Interior pivot.
  // Both entry timeframes in next-open mode still require the proper confirmed pivot.
  CMarcoPivotEntry::enabled=false;endpoint.time=armed+420;endpoint.price=exterior;
  h.m_m1PivotConfirmations={{armed+420,armed+480,exterior,!bull}};
  h.m_pivotConfirmations=h.m_m1PivotConfirmations;
  h.m_htf_lbs[0].m1ConfirmTime=0;
  CHECK(!h.GetM1EntryPivot(0,armed+479,pt,price,ct));
  CHECK(h.GetM1EntryPivot(0,armed+480,pt,price,ct));
  CHECK(h.GetSetupIndWaitPivot(0,armed+480,&zz,pt,price,ct));
  h.m_pivotConfirmations[0].price+=1;
  CHECK(!h.GetSetupIndWaitPivot(0,armed+480,&zz,pt,price,ct));
  h.m_htf_lbs[0].indEntry=false;
  CHECK(!h.GetM1EntryPivot(0,armed+480,pt,price,ct));
  CHECK(!h.GetLatestEntryPivot(0,armed+480,&zz,true,pt,price,ct));
  CHECK(!h.SetupTouched(0,armed+480)); // Real LB cache entries cannot arm new trades.
 }
 for(bool bull:{false,true}){
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_tradeTF=2;h.m_sim=&sim;
  CInducementZone inner{"inner",bull,true,false,true,9000,10000,8000,100,110};
  CInducementZone outer{"outer",bull,true,false,false,9000,0,8100,bull?80.:120.,bull?90.:130.};
  ind.m_zones.data={&inner,&outer};
  h.RegisterIndMitigations(10120);CHECK(h.m_htf_lb_count==1);
  CHECK(!h.LastIndInStack(0,10120)&&!h.SetupTouched(0,10120));
  outer.isInducement=false;CHECK(h.LastIndInStack(0,10120));outer.isInducement=true;
  outer.structureRejected=true;CHECK(h.LastIndInStack(0,10120));outer.structureRejected=false;
  outer.isBullish=!bull;CHECK(h.LastIndInStack(0,10120));outer.isBullish=bull;
  outer.qualifiedTime=11000;CHECK(h.LastIndInStack(0,10120));outer.qualifiedTime=9000;
  outer.zoneLow=100;outer.zoneHigh=110;CHECK(h.LastIndInStack(0,10120)); // Equal bounds are not a stack.
  outer.zoneLow=bull?80:120;outer.zoneHigh=bull?90:130;
  outer.isMitigated=true;outer.mitigationTime=9900;CHECK(h.LastIndInStack(0,10120)); // Previously completed zone.
  outer.mitigationTime=10200;
  h.RegisterIndMitigations(10319);CHECK(h.m_htf_lb_count==1);
  h.RegisterIndMitigations(10320);CHECK(h.m_htf_lb_count==2);
  CHECK(!h.SetupTouched(0,10320)&&h.SetupTouched(1,10320));
  CHECK(!h.IndPivotReady(1,10120,bull?79:131,10400,10400)); // No pre-outer-mitigation pivot reuse.
  CHECK(h.IndPivotReady(1,10320,bull?79:131,10400,10400));
  CInducementZone last{"last",bull,true,false,false,10320,0,8200,bull?60.:140.,bull?70.:150.};
  ind.m_zones.data={&last,&outer,&inner}; // Ordering in storage cannot select the winner.
  CHECK(!h.SetupTouched(0,10400)&&!h.SetupTouched(1,10400));
  last.isMitigated=true;last.mitigationTime=10500;
  h.RegisterIndMitigations(10620);CHECK(h.m_htf_lb_count==3);
  CHECK(!h.SetupTouched(0,10620)&&!h.SetupTouched(1,10620)&&h.SetupTouched(2,10620));
  CHECK(h.m_htf_lbs[2].indAvailable==10620);
  last.mitigationTime=10200; // Same-candle mitigation still belongs to the outermost zone.
  CHECK(!h.LastIndInStack(1,10620));
 }
 for(bool bull:{false,true}){
  Ind ind;MS ms;ZigZag zz;Sim sim{&ind,&ms,&zz};Harness h;h.m_sim=&sim;
  CInducementZone setup{"setup",bull,true,false,true,9000,10000,8000,100,110};
  CInducementZone opposite{"opposite",!bull,true,false,true,8500,9200,8000,bull?120.:80.,bull?130.:90.};
  ms.protected_level_time=9000;ms.trend=bull?-1:1;sim.goldAnchorBar={10000};sim.goldAnchorLow={9000};sim.goldAnchorHigh={9000};
  Endpoint start{9000,100},peak{9500,bull?140.:70.};Pivot pv{&peak,bull,"ZZ_1",&start};
  zz.pivots.data={&pv};ind.m_zones.data={&setup,&opposite};string linked;
  CHECK(h.MitigatingLegFromOpposingInd(&setup,linked)&&linked=="opposite");
  opposite.isBullish=bull;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));opposite.isBullish=!bull;
  opposite.isInducement=false;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));opposite.isInducement=true;
  opposite.structureRejected=true;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));opposite.structureRejected=false;
  opposite.isMitigated=false;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));opposite.isMitigated=true;
  opposite.qualifiedTime=9201;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));opposite.qualifiedTime=8500;
  opposite.mitigationTime=8900;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked)); // Prior unrelated leg.
  opposite.mitigationTime=9600;CHECK(h.MitigatingLegFromOpposingInd(&setup,linked)); // Inside protected structure.
  opposite.mitigationTime=10000;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked)); // Same candle: order unknown.
  opposite.mitigationTime=9200;
  // Internal pivots, including a newer opposite swing, do not reset the protected anchor.
  Endpoint nextStart{9600,100},nextPeak{9800,bull?141.:69.};Pivot next{&nextPeak,bull,"ZZ_2",&nextStart};
  zz.pivots.data.push_back(&next);CHECK(h.MitigatingLegFromOpposingInd(&setup,linked));
  sim.goldAnchorLow[0]=9300;sim.goldAnchorHigh[0]=9300;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));
  sim.goldAnchorLow[0]=9000;sim.goldAnchorHigh[0]=9000;
  // Enabled policy defers this strategy veto until the actual fill can override it.
  Harness permitted;permitted.m_sim=&sim;permitted.m_tradeTF=2;permitted.m_activeIndEntryOverride=true;
  permitted.RegisterIndMitigations(10120);int pk=permitted.FindCachedLB("IND_ENTRY_setup");CHECK(pk>=0);
  CHECK(permitted.m_htf_lbs[pk].touchCount==0&&!permitted.m_htf_lbs[pk].isMitigated&&permitted.m_htf_lbs[pk].sourceActive);
  // Registration consumes the setup permanently without any wait state.
  h.RegisterIndMitigations(10120);int k=h.FindCachedLB("IND_ENTRY_setup");CHECK(k>=0);
  CHECK(h.m_htf_lbs[k].touchCount==1&&h.m_htf_lbs[k].isMitigated&&!h.m_htf_lbs[k].sourceActive);
  CHECK(!h.SetupTouched(k,10120));
  CHECK(!h.m_htf_lbs[k].opposingWait.required&&!h.m_htf_lbs[k].indWait.waiting&&!h.m_htf_lbs[k].opposingLBWait.waiting);
  int count=h.m_htf_lb_count;opposite.isMitigated=false;zz.pivots.data.clear();
  h.RegisterIndMitigations(11000);CHECK(h.m_htf_lb_count==count);
  CHECK(h.m_htf_lbs[k].touchCount==1&&!h.SetupTouched(k,11000));
 }
 // An unmitigated deeper IND from before midnight still participates in
 // the outermost-zone guard; the session fix must not bypass this protection.
 for(bool bull:{false,true}){
  const datetime day=1795392000LL;
  Ind ind;MS ms;Sim sim{&ind,&ms};Harness h;h.m_sim=&sim;h.m_tradeTF=1;
  CInducementZone inner{"inner",bull,true,false,true,day+60,day+2400,day-3600,100,110};
  CInducementZone outer{"outer",bull,true,false,false,day-60,0,day-7200,bull?90.:120.,bull?95.:125.};
  ind.m_zones.data={&inner,&outer};h.RegisterIndMitigations(day+2460);
  CHECK(!h.LastIndInStack(0,day+2520));
  outer.isMitigated=true;outer.mitigationTime=day+1200;
  CHECK(h.LastIndInStack(0,day+2520));
 }
 std::cout<<checks<<" IND registration/pivot/guard checks passed\n";
}
"""
cluster=(inc/'lb_entry_clusters.mqh').read_text()
cluster=cluster.replace('SMarcoLBClusterNode nodes[];', 'std::vector<SMarcoLBClusterNode> nodes;')
compiler=shutil.which('g++') or 'C:/MinGW/bin/g++.exe'
with tempfile.TemporaryDirectory(prefix='gold_devanci_test_') as folder:
 cpp=Path(folder)/'test.cpp';exe=Path(folder)/'test.exe';cpp.write_text(mock+policy+cluster+harness+methods+tests)
 subprocess.run([compiler,'-std=c++17',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
print(f'{len(preserved)} management/guard bodies preserved with three explicit Gold IND linkage bypasses; legacy SL and input names/types preserved; event exits tested separately')

for setting,member in [('InpSLSweptEntryGuardrails','m_slsweptEntryGuardrails'),('InpSLSweptExitGuardrails','m_slsweptExitGuardrails')]:
    assert re.search(r'input bool '+setting+r' = (true|false);',new)
    assert f'instance.{member}={setting};' in new

# Verify the real entry scan and TF selection use the same tested session gate.
scan=engine[engine.index('// 3. SCAN NEW ENTRY TRIGGERS'):engine.index('double candidateBid=executionBid') ]
assert 'if(!IndSessionReady(k,m_sim.run_time[i])) continue;' in scan
assert 'OutsideSession' not in scan
assert 'IndSessionReady(k,now)' in method(engine,'ObserveTFPreferences')
