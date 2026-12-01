"""Execute Gold's production protected-pivot guard, IND allocation and reversal managers."""
from pathlib import Path
import re, shutil, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
inc=root/'Include/Custom/Marcotrades'
engine=(inc/'gold_deVanci_backtest.mqh').read_text()
def method(name):
 m=re.search(r'^   \w+\s+'+name+r'\(',engine,re.M)
 a=engine.index('{',m.end()); b=a+1; depth=1
 while depth:
  depth+=(engine[b]=='{')-(engine[b]=='}');b+=1
 return engine[m.start():b]

# Entry gates must all precede the mutation that closes the old trade.
entry=engine[engine.index('            bool replacementNeeded=false;'):]
close=entry.index('if(!ReverseGoldTrades(')
defer=entry.index('if(DeferGoldReversal(')
for gate in ['blockNewTrade)', 'CTradeRejection::InvalidSL', 'CTradeRejection::LowRR',
             'CalculateLotSize(', 'if(brokerRejection!=0)', '!MathIsValidNumber(stopProfit)']:
 assert entry.index(gate)<defer<close,gate
assert entry.count('if(m_htf_lbs[k].indEntry) { replacementNeeded=true; continue; }')==2
assert 'ApplyStructureExits(' not in engine
assert 'ApplyProfitGiveback(' not in engine
assert 'ExtendFromNewLB(' not in engine
assert 'FitLadderVolumes(plan' not in engine
assert 'CGoldDeVanciExits::Build(plan' in engine
assert 'm_tpTF                   = entryTF==ENTRY_TF_LB ? trdTF : (ENUM_TIMEFRAMES)entryTF' in engine
assert 'replacingOpposite && (m_trades[t].direction==1)!=isBull' in engine

parts=[(root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text().replace('int PeriodSeconds(int){return 60;}','int PeriodSeconds(int tf){return tf*60;}'),
       (inc/'staged_tp.mqh').read_text(),
       (inc/'gold_deVanci_entry.mqh').read_text(),
       re.sub(r'^#include.*\n','',(inc/'gold_deVanci_exits.mqh').read_text(),flags=re.M)]
parts.append(r'''
enum {POINTER_INVALID=0};
template<class T>int CheckPointer(T*p){return p?1:0;}
double MathRound(double v){return std::round(v);}
enum {TIME_DATE=1,TIME_SECONDS=2};
template<class T>int ArraySize(const std::vector<T>&v){return (int)v.size();}
template<class T>void ArrayResize(std::vector<T>&v,int n){v.resize(n);}
template<class...T>void PrintFormat(T...){}
template<class...T>string StringFormat(T...){return "";}
void Print(string){}
string TimeToString(datetime v,int){return std::to_string(v);}
string EnumToString(int v){return std::to_string(v);}
string StringSubstr(const string&s,int start){return s.substr(start);}
struct CInducementZone {
 string id; bool isBullish=false,isInducement=true,structureRejected=false,isMitigated=false;
 datetime qualifiedTime=50,mitigationTime=0; double zoneHigh=120,zoneLow=110;
};
template<class T>struct ObjArray {std::vector<T*> data; int Total(){return data.size();}T* At(int i){return data.at(i);}};
struct Ind {ObjArray<CInducementZone> m_zones;};
struct MS {datetime protected_level_time=100; int trend=1;};
struct Sim {Ind *indLtf,*indHtf; MS* msHtf;double spreadVal=0;std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh;};
struct Trade {
 bool goldBreakevenPending=false;datetime goldHalfStopAt=0;
 bool isOpen=true,edgeIntrabar=false; datetime openTime=100,closeTime=0,goldEntryBar=0;SGoldSweepExit goldSweepExit{};SGoldSweepRepeat goldSweepRepeat{};int goldSweepEntryTF=0;
 double goldSweepEntryPivot=0;datetime goldConversionAfter=0,goldConversionEvent=0;SGoldSweepSignal goldConversionSignal{};
 datetime goldSweepTime=0;bool goldSweepOpenedFlat=false,goldStopped=false,goldSweepReplacementAttempted=false;SGoldSweepSignal goldSweepReplacement{};
 double edgeBid=0,edgeHigh=0,edgeLow=0,slPrice=0;
 double openPrice=100,tpPrice=140,lots=4,riskAmount=40,realizedProfit=0,closePrice=0;
 int direction=1,goldIndTargetCount=0; ulong ticket=1;
 string symbol="X",outcome,goldIndTargets,goldIndSeen;SMarcoTPPlan tpPlan;SGoldProfitFallback goldFallback{};std::vector<SGoldIndExit> goldIndExits;
 string goldIndPaidMitigations,goldDeferredZone;bool goldReversalDeferred=false;datetime goldDeferredMitigation=0;
};
struct SBacktestGlobalTrade {string symbol;int setupTF,direction;ulong ticket;datetime openTime,closeTime;double openPrice,tpPrice;};
struct CTradeRejection {static bool OppositeDirection(bool buy,int direction){return (buy?1:-1)!=direction;}};
struct EntryContext {
 datetime available=0,eventTime=0;int direction=0;double close=0;SGoldSweepSignal sweep{};
 std::vector<datetime> times;std::vector<double> highs,lows;
 bool replaces=false;
 bool repeatRequired=false,repeatStillValid=true;datetime repeatPivotTime=110;double repeatPivotPrice=90;
 void ResolveGoldSweepRepeat(SGoldSweepRepeat &state,datetime now,bool patternWait=false){
  SGoldSweepSignal fresh{};GoldSweepAtClose(now,fresh);
  CGoldRepeatedSweep::Step(state,fresh,now,available==now?eventTime:0,available==now?direction:0,
                          repeatRequired&&(fresh.direction==1?state.blockedBuy.time:state.blockedSell.time)>0,repeatStillValid,replaces,repeatPivotTime,repeatPivotPrice);
 }
 bool GoldSweepReplaces(datetime original,int direction,const SGoldSweepSignal &s){return replaces&&original>0&&direction==-s.direction;}
 bool foundMitigation=true;int supporting=1;datetime mitigation=200,openedSeen=0;
 bool GoldSweepAtClose(datetime now,SGoldSweepSignal &out){out=sweep;return sweep.available==now;}
 datetime GoldSignalClose(datetime now){return now;}
 int frame=1;
 double protectedPrice=0;
 double GoldStructureProtectedPrice(datetime,datetime,int){return protectedPrice;}
 bool GoldStructureAtClose(datetime now,datetime &at,int &dir,double &price){at=eventTime;dir=direction;price=close;return now==available&&dir!=0;}
 bool GoldReversalMitigation(bool,datetime opened,datetime,datetime,double,double,datetime,datetime &at,int &count){openedSeen=opened;at=mitigation;count=supporting;return foundMitigation;}
};
struct Cached {bool isBullish=false;datetime entryTriggerTime=200,indAvailable=260;double zoneLow=80,zoneHigh=120;string id="IND_ENTRY_first";};
class CMarcoBacktestInstance {
public:
 Sim m_sim;std::vector<Trade> m_trades;string m_symbol="X";int m_tradeTF=1,m_tpTF=1,m_wins=0,m_losses=0;
 EntryContext* m1LBContext=nullptr;
 std::vector<Cached> m_htf_lbs;
 double m_currentBalance=500,m_fallbackRR=4;
 SGoldSweepRepeat m_goldSweepEntryRepeat{};std::vector<SGoldSweepRejection> m_goldSweepRejections;
 bool m_enableSLSweptEntries=true,m_enableSLSweptExits=true;
 bool m_slsweptEntryGuardrails=true,m_slsweptExitGuardrails=true;
 bool breakevenIndPresent=false;
 bool GoldBreakevenIndPresent(int,datetime,string& id){id="entry-zone";return breakevenIndPresent;}
 bool conversionIndPresent=true;
 bool GoldConversionIndPresent(int,datetime,string&){return conversionIndPresent;}
 bool sweepIndBlocked=false;
 bool GoldSweepIndBlocked(const SGoldSweepSignal&,datetime){return sweepIndBlocked;}
 bool sweepNearIndBlocked=false;
 bool GoldSweepNearIndBlocked(const SGoldSweepSignal&,datetime){return sweepNearIndBlocked;}
 int EntryFrame(){return m_tpTF;} int ExecutionTF(){return m_tpTF;}
 static std::vector<SBacktestGlobalTrade> s_global_trades;
 static std::vector<CMarcoBacktestInstance*> owners;
 ~CMarcoBacktestInstance(){owners.erase(std::remove(owners.begin(),owners.end(),this),owners.end());}
 CMarcoBacktestInstance* ReplacementOwner(int tf){for(auto o:owners)if(o->m_tradeTF==tf)return o;return nullptr;}
 void SyncGlobalTrades(){for(auto&t:m_trades){bool found=false;for(auto&g:s_global_trades)if(g.setupTF==m_tradeTF&&g.ticket==t.ticket){g.closeTime=t.closeTime;found=true;break;}
 if(!found)s_global_trades.push_back({"X",m_tradeTF,t.direction,t.ticket,t.openTime,t.closeTime,t.openPrice,t.tpPrice});}}
''')
for name in ['RememberGoldSweepRejection','CopyGoldSweepRejections','SyncGoldSweepRepeatBlocks','GuardGoldBreakeven','ApplyGoldPendingBreakeven','MitigatingLegFromOpposingInd','SnapshotGoldTargets','HasGoldIndExit','QueueGoldIndExit','ApplyGoldIndPartials','ResolveClosedBar','ApplyGoldStructureFallback','ApplyGoldSweepConversions','ApplyGoldSweepExits',
             'ReplacementTrade','CloseForGoldReversal','PartialForDeferredGoldReversal','DeferGoldReversal','ReverseGoldTrades']:
 s=method(name).replace("s_replayOwners","owners").replace("m_sim.goldGuardIndHtf.","m_sim.indHtf.") # Fixture contains guard zones.
 for ptr in ['setup','opposite','zone','owner','m1LBContext']:
  s=s.replace(ptr+'.',ptr+'->')
 for ptr in ['msHtf','indHtf','indLtf']:
  s=s.replace('m_sim.'+ptr+'.','m_sim.'+ptr+'->')
 parts.append(s)
parts.append(r'''
};
std::vector<SBacktestGlobalTrade> CMarcoBacktestInstance::s_global_trades;
std::vector<CMarcoBacktestInstance*> CMarcoBacktestInstance::owners;
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void eq(double a,double b){CHECK(std::abs(a-b)<1e-8);}
Trade trade(bool buy){Trade t;t.direction=buy?1:-1;CHECK(CGoldDeVanciExits::Build(t.tpPlan,buy,100,buy?90:110));return t;}
int main(){
 // A blocked entry in another setup scenario arms this position's exit wait.
 for(bool buy:{false,true})for(int scope=0;scope<3;scope++){
  CMarcoBacktestInstance source,h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  source.m_tradeTF=3;source.m_tpTF=scope==1?3:1;if(scope==2)source.m_symbol="OTHER";
  h.owners={&source,&h};h.m_trades={trade(buy)};h.m_slsweptExitGuardrails=false;
  int d=buy?-1:1;double price=buy?115:85;SGoldSweepSignal old={120,200,110,100.,d};
  source.RememberGoldSweepRejection(source.m_goldSweepEntryRepeat,old,200);
  c.repeatRequired=true;c.available=300;c.eventTime=280;c.direction=d;c.close=price;
  c.sweep={260,300,250,100.,d};c.sweep.singleStructure=true;
  h.ApplyGoldSweepExits(300,301,price,price);
  CHECK(h.m_trades[0].goldSweepRepeat.waiting==(scope==0));
  eq(h.m_trades[0].tpPlan.remaining,scope==0?1:.5);
 }
 // Shared blocked-sweep premises, with per-position execution and exit guardrails.
 for(bool buy:{false,true})for(bool convert:{false,true})for(bool veto:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.m_trades={trade(buy)};int d=buy?-1:1;double price=buy?115:85;
  c.available=200;c.eventTime=140;c.direction=d;c.close=price;
  c.sweep={120,200,110,100.,d};h.sweepIndBlocked=true;
  h.ApplyGoldSweepExits(200,201,price,price);eq(h.m_trades[0].tpPlan.remaining,1);
  CHECK((d==1?h.m_trades[0].goldSweepRepeat.blockedBuy.time:h.m_trades[0].goldSweepRepeat.blockedSell.time)==120);
  CHECK(h.m_goldSweepEntryRepeat.blockedBuy.time==0&&h.m_goldSweepEntryRepeat.blockedSell.time==0);
  h.sweepIndBlocked=false;c.repeatRequired=true;
  c.available=300;c.eventTime=280;c.sweep={260,300,250,100.,d};c.sweep.singleStructure=true;
  h.ApplyGoldSweepExits(300,301,price,price);eq(h.m_trades[0].tpPlan.remaining,1);CHECK(h.m_trades[0].goldSweepRepeat.waiting);
  h.ApplyGoldSweepExits(300,302,price,price);eq(h.m_trades[0].tpPlan.remaining,1);
  c.available=400;c.eventTime=380;c.direction=convert?-d:d;c.replaces=convert;h.sweepIndBlocked=veto;
  if(convert)c.sweep={340,400,330,100.,-d};
  h.ApplyGoldSweepExits(400,401,price,price);
  CHECK(!h.m_trades[0].goldSweepRepeat.waiting&&h.m_trades[0].goldSweepRepeat.released);
  eq(h.m_trades[0].tpPlan.remaining,convert||veto?1:.5);
  auto before=h.m_trades[0].tpPlan.remaining;h.ApplyGoldSweepExits(400,402,price,price);eq(h.m_trades[0].tpPlan.remaining,before);
 }
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.m_trades={trade(buy),trade(buy)};int d=buy?-1:1;double price=buy?115:85;
  SGoldSweepSignal old={120,200,110,100.,d};
  h.RememberGoldSweepRejection(h.m_goldSweepEntryRepeat,old,200);
  // The entry rejection alone must arm both exits, even with exit guards off.
  h.m_slsweptExitGuardrails=false;
  c.repeatRequired=true;c.available=300;c.eventTime=280;c.direction=d;c.close=price;
  c.sweep={260,300,250,100.,d};c.sweep.singleStructure=true;
  h.ApplyGoldSweepExits(300,301,price,price);
  eq(h.m_trades[0].tpPlan.remaining,1);eq(h.m_trades[1].tpPlan.remaining,1);
  CHECK(h.m_trades[0].goldSweepRepeat.waiting&&h.m_trades[1].goldSweepRepeat.waiting);
 }
 // Exit guard appearing during the wait must not revive on a later structure.
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.m_trades={trade(buy)};int d=buy?-1:1;double price=buy?115:85;
  SGoldSweepSignal old={120,200,110,100.,d};h.RememberGoldSweepRejection(h.m_trades[0].goldSweepRepeat,old,200);
  c.repeatRequired=true;c.available=300;c.eventTime=280;c.direction=d;c.close=price;c.sweep={260,300,250,100.,d};
  h.ApplyGoldSweepExits(300,301,price,price);CHECK(h.m_trades[0].goldSweepRepeat.waiting);
  h.sweepIndBlocked=true;c.available=350;c.eventTime=0;h.ApplyGoldSweepExits(350,351,price,price);
  CHECK(!h.m_trades[0].goldSweepRepeat.waiting);
  h.sweepIndBlocked=false;c.available=400;c.eventTime=380;h.ApplyGoldSweepExits(400,401,price,price);
  eq(h.m_trades[0].tpPlan.remaining,1);
 }
 // Real manager routes: 1R fallback modes, third structure and sweep partial.
 for(bool buy:{false,true})for(bool hold:{false,true})for(int mode=0;mode<3;mode++){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.breakevenIndPresent=hold;h.m_trades={trade(buy)};auto &t=h.m_trades[0];int d=t.direction;
  t.goldFallback.peakR=3;c.available=200;c.eventTime=140;c.direction=-d;c.close=100+d*15;
  CGoldDeVanciExits::ConfigureOneRDrop((ENUM_GOLD_ONE_R_DROP)mode);
  h.ApplyGoldStructureFallback(200,c.close,c.close,201);
  bool requested=mode!=0;
  CHECK(t.goldBreakevenPending==(hold&&requested));
  eq(CMarcoStagedTP::Stop(t.tpPlan),(!hold&&requested)?100:100-d*10);
  eq(t.tpPlan.remaining,mode==1?1:.5);eq(t.realizedProfit,mode==1?0:30);
  c.available=300;c.eventTime=240;h.ApplyGoldStructureFallback(300,c.close,c.close,301);
  c.available=400;c.eventTime=340;h.ApplyGoldStructureFallback(400,c.close,c.close,401);
  CHECK(t.goldBreakevenPending==hold);eq(CMarcoStagedTP::Stop(t.tpPlan),hold?100-d*10:100);
  if(hold)CHECK(t.tpPlan.sequence.time[1]==0);
  double remaining=t.tpPlan.remaining,profit=t.realizedProfit,balance=h.m_currentBalance;
  h.ApplyGoldPendingBreakeven(450,451,c.close,c.close);CHECK(t.goldBreakevenPending==hold);
  h.breakevenIndPresent=false;
  h.ApplyGoldPendingBreakeven(500,499,c.close,c.close);CHECK(t.goldBreakevenPending==hold); // No future fill.
  h.ApplyGoldPendingBreakeven(500,501,100-d*6,100-d*6);CHECK(t.goldBreakevenPending==hold); // Invalid stop side.
  h.ApplyGoldPendingBreakeven(600,601,c.close,c.close);CHECK(!t.goldBreakevenPending);
  eq(CMarcoStagedTP::Stop(t.tpPlan),hold?100-d*5:100);if(hold){CHECK(t.tpPlan.extensionTime==601);CHECK(t.goldHalfStopAt==600);CHECK(!t.tpPlan.breakeven);}
  h.ApplyGoldPendingBreakeven(700,701,c.close,c.close);
  eq(t.tpPlan.remaining,remaining);eq(t.realizedProfit,profit);eq(h.m_currentBalance,balance);
 }
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.breakevenIndPresent=true;h.m_trades={trade(buy)};auto &t=h.m_trades[0];int d=t.direction;
  c.available=200;c.eventTime=140;c.direction=-d;c.close=100+d*15;
  c.sweep={140,200,100,100.,-d};c.sweep.singleStructure=true;
  h.ApplyGoldSweepExits(200,201,c.close,c.close);
  CHECK(t.goldBreakevenPending);eq(t.tpPlan.remaining,.5);eq(t.realizedProfit,30);eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*10);
  h.breakevenIndPresent=false;h.ApplyGoldPendingBreakeven(300,301,c.close,c.close);
  CHECK(!t.goldBreakevenPending);eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*5);eq(t.tpPlan.remaining,.5);CHECK(!t.tpPlan.breakeven);
  // Existing tighter protection must never be loosened by a newly appearing IND.
  CMarcoStagedTP::TightenStop(t.tpPlan,100+d*5);t.goldBreakevenPending=true;h.breakevenIndPresent=true;
  h.ApplyGoldPendingBreakeven(400,401,c.close,c.close);CHECK(!t.goldBreakevenPending);eq(CMarcoStagedTP::Stop(t.tpPlan),100+d*5);
  t.isOpen=false;t.goldBreakevenPending=true;h.ApplyGoldPendingBreakeven(500,501,c.close,c.close);CHECK(!t.goldBreakevenPending);
 }
 CGoldDeVanciExits::ConfigureOneRDrop(GOLD_ONE_R_CLOSE_HALF);

 // Midpoint protection preserves original risk and requires a later paid event.
 for(bool buy:{false,true})for(bool newInd:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.m_trades={trade(buy)};auto &t=h.m_trades[0];int d=t.direction;
  t.goldBreakevenPending=true;h.ApplyGoldPendingBreakeven(200,201,115,85);
  eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*5);eq(t.tpPlan.initialSL,100-d*10);CHECK(t.goldHalfStopAt==200);
  // A quote after mitigation does not repeatedly halve the remaining distance.
  h.ApplyGoldPendingBreakeven(220,221,115,85);eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*5);
  // Even a same-close profit event cannot immediately undo the midpoint.
  auto requested=t.tpPlan;CMarcoStagedTP::TightenStop(requested,100);
  h.GuardGoldBreakeven(0,requested,200,202,true);eq(CMarcoStagedTP::Stop(requested),100-d*5);
  // The existing 1R fallback can book its half, but cannot promote the stop.
  t.goldFallback.peakR=3;CGoldDeVanciExits::ConfigureOneRDrop(GOLD_ONE_R_BOTH);
  c={260,210,-d,100.0+d*15};h.ApplyGoldStructureFallback(260,c.close,c.close,261);
  eq(t.tpPlan.remaining,.5);eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*5);CHECK(t.goldHalfStopAt==200);
  h.breakevenIndPresent=newInd;
  // A later opposite sweep books its normal partial, and requests BE.
  c={320,270,-d,100.0+d*15};c.sweep={270,320,220,100.,-d};c.sweep.singleStructure=true;
  h.ApplyGoldSweepExits(320,321,c.close,c.close);eq(t.tpPlan.remaining,.25);
  eq(CMarcoStagedTP::Stop(t.tpPlan),newInd?100-d*5:100);
  CHECK(t.goldBreakevenPending==newInd);CHECK((t.goldHalfStopAt>0)==newInd);
  if(newInd){h.breakevenIndPresent=false;h.ApplyGoldPendingBreakeven(400,401,c.close,c.close);eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*5);CHECK(t.goldHalfStopAt==400);}
 }
 // Confirmed IND partials promote midpoint only after booking a valid volume.
 for(bool buy:{false,true})for(bool block:{false,true})for(bool small:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.m_trades={trade(buy)};auto &t=h.m_trades[0];int d=t.direction;
  t.goldBreakevenPending=true;h.ApplyGoldPendingBreakeven(200,201,115,85);
  if(small)t.lots=.01;
  h.breakevenIndPresent=block;
  h.QueueGoldIndExit(0,"later",210,270,100+d*30,100+d*30);
  c={330,280,-d,100.0+d*20};c.protectedPrice=100+d*30;h.ApplyGoldIndPartials(330,c.close,c.close,331);
  eq(CMarcoStagedTP::Stop(t.tpPlan),100-d*5);
  c={390,340,-d,100.0+d*20};h.ApplyGoldIndPartials(390,c.close,c.close,391);
  eq(t.tpPlan.remaining,small?1:.5);eq(CMarcoStagedTP::Stop(t.tpPlan),(small||block)?100-d*5:100);
  CHECK((t.goldHalfStopAt>0)==(small||block));
 }
 // Screenshot SELL: the post-mitigation retracement no longer stops at entry.
 {
  CMarcoBacktestInstance h;Trade t=trade(false);t.openPrice=3643.033;t.riskAmount=115.42;
  CGoldDeVanciExits::Build(t.tpPlan,false,3643.033,3671.888);
  CGoldDeVanciExits::Fill(t.tpPlan,.5,3630.488,150,false,4);
  t.realizedProfit=t.tpPlan.realizedR*t.riskAmount;t.goldBreakevenPending=true;h.m_trades={t};
  double oldStep=step;step=.001;
  h.ApplyGoldPendingBreakeven(200,201,3643.549,3643.770);
  auto &x=h.m_trades[0];CHECK(std::abs(CMarcoStagedTP::Stop(x.tpPlan)-3657.4605)<=.000501);
  CHECK(!x.tpPlan.breakeven);eq(x.tpPlan.initialSL,3671.888);
  h.ResolveClosedBar(260,3641.634,3643.953,3641.355,3643.226,.221,.1);
  CHECK(x.isOpen);eq(x.tpPlan.remaining,.5);
  h.ResolveClosedBar(320,3643.271,3645.974,3643.266,3645.370,.221,.1);
  CHECK(x.isOpen);eq(x.tpPlan.remaining,.5);step=oldStep;
 }
 // The reduced stop is executable, and loss accounting still uses the original R.
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;h.m_trades={trade(buy)};auto &t=h.m_trades[0];int d=t.direction;
  t.goldBreakevenPending=true;h.ApplyGoldPendingBreakeven(200,201,115,85);
  h.ResolveClosedBar(260,100,buy?102:106,buy?94:98,100,0,.1);
  CHECK(!t.isOpen);eq(t.realizedProfit,-20);eq(t.tpPlan.realizedR,-.5);eq(t.tpPlan.initialSL,100-d*10);
 }
 CGoldDeVanciExits::ConfigureOneRDrop(GOLD_ONE_R_CLOSE_HALF);
 // The original SL still executes while breakeven is held; release cannot revive the trade.
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;h.m_trades={trade(buy)};auto &t=h.m_trades[0];
  h.breakevenIndPresent=true;SMarcoTPPlan requested=t.tpPlan;
  CMarcoStagedTP::TightenStop(requested,100);h.GuardGoldBreakeven(0,requested,200,201);t.tpPlan=requested;
  CHECK(t.goldBreakevenPending);h.ResolveClosedBar(200,100,111,89,100,0,.1);
  CHECK(!t.isOpen);eq(t.realizedProfit,-40);double balance=h.m_currentBalance;
  h.breakevenIndPresent=false;h.ApplyGoldPendingBreakeven(300,301,115,115);
  CHECK(!t.goldBreakevenPending);CHECK(!t.isOpen);eq(h.m_currentBalance,balance);
 }
 // Source conversion: matching active IND closes now; otherwise exactly the
 // next distinct confirmed structure closes, irrespective of its direction.
 for(bool buy:{false,true})for(bool hasInd:{false,true})for(int next:{-1,1})for(bool partial:{false,true})for(bool fast:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.owners={&h};h.s_global_trades.clear();h.conversionIndPresent=hasInd;c.replaces=true;
  Trade t;t.direction=buy?1:-1;t.goldSweepTime=100;t.goldSweepEntryTF=1;t.goldSweepEntryPivot=buy?90:110;
  CGoldDeVanciExits::Build(t.tpPlan,buy,100,buy?90:110);if(partial)t.tpPlan.remaining=.5;
  h.m_trades={t};auto &x=h.m_trades[0];
  c.available=200;c.eventTime=140;c.direction=-t.direction;c.close=buy?102:98;
  c.sweep={120,200,150,buy?110.:90.,-t.direction};c.sweep.singleStructure=fast;
  h.ApplyGoldSweepExits(200,201,102,103);
  CHECK(x.isOpen==!hasInd);CHECK(x.goldConversionAfter==(hasInd?0:200));
  if(hasInd){CHECK(x.closeTime==201);CHECK(x.tpPlan.remaining==0);continue;}
  eq(x.tpPlan.remaining,partial?.5:1);CHECK(!x.goldSweepExit.active);
  h.ApplyGoldSweepExits(200,202,102,103);CHECK(x.isOpen); // Same close cannot count twice.
  h.conversionIndPresent=true; // The initial decision is frozen; later zones do not accelerate it.
  c.available=250;c.direction=0;h.ApplyGoldSweepExits(250,251,102,103);CHECK(x.isOpen);
  c.available=300;c.eventTime=140;c.direction=next;h.ApplyGoldSweepExits(300,301,102,103);CHECK(x.isOpen);
  c.available=400;c.eventTime=340;c.direction=next;h.ApplyGoldSweepExits(400,401,102,103);
  CHECK(!x.isOpen&&x.closeTime==401&&x.goldConversionAfter==0);eq(x.closePrice,buy?102:103);eq(x.tpPlan.remaining,0);
  CHECK(x.goldSweepReplacement.time==120);double balance=h.m_currentBalance;
  h.ApplyGoldSweepExits(400,402,102,103);eq(h.m_currentBalance,balance);
 }
 // Exit guards still veto the original conversion; an actual stop remains live while waiting.
 for(bool buy:{false,true})for(int mode=0;mode<3;mode++){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.owners={&h};h.s_global_trades.clear();h.conversionIndPresent=false;c.replaces=true;
  Trade t;t.direction=buy?1:-1;t.goldSweepTime=100;t.goldSweepEntryTF=1;
  CGoldDeVanciExits::Build(t.tpPlan,buy,100,buy?90:110);h.m_trades={t};
  c.available=200;c.eventTime=140;c.direction=-t.direction;c.sweep={120,200,150,buy?110.:90.,-t.direction};
  if(mode==0)h.sweepIndBlocked=true;
  if(mode==1)h.m_enableSLSweptExits=false;
  h.ApplyGoldSweepExits(200,201,100,101);CHECK(h.m_trades[0].isOpen);
  CHECK(h.m_trades[0].goldConversionAfter==(mode==2?200:0));
  if(mode==2){
   h.ResolveClosedBar(200,100,111,89,100,0,.1);CHECK(!h.m_trades[0].isOpen);
   double balance=h.m_currentBalance;c.available=300;c.eventTime=240;c.direction=t.direction;
   h.ApplyGoldSweepExits(300,301,100,101);eq(h.m_currentBalance,balance);
  }
 }

 // Both target and protected roles must map to the requested physical side.
 CHECK(CGoldDeVanciEntry::StructureSide(false,1,100,180)==100);
 CHECK(CGoldDeVanciEntry::StructureSide(true,1,100,180)==180);
 CHECK(CGoldDeVanciEntry::StructureSide(false,-1,180,100)==100);
 CHECK(CGoldDeVanciEntry::StructureSide(true,-1,180,100)==180);
 CHECK(CGoldDeVanciEntry::StructureSide(true,0,180,100)==0);
 for(bool buy:{false,true})for(int oldTrend:{-1,1})for(int currentTrend:{-1,1}){
  datetime oldProtected=oldTrend==1?100:180,oldTarget=oldTrend==1?180:100;
  datetime currentProtected=currentTrend==1?200:280,currentTarget=currentTrend==1?280:200;
  // Same-direction BOS and reversing CHoCH use the previous structure on the break candle.
  CHECK(CGoldDeVanciEntry::MitigationAnchor(buy,true,oldTrend,oldProtected,oldTarget,currentTrend,currentProtected,currentTarget)==(buy?180:100));
  // A normal candle uses the current structure, including target-side pivots.
  CHECK(CGoldDeVanciEntry::MitigationAnchor(buy,false,oldTrend,oldProtected,oldTarget,currentTrend,currentProtected,currentTarget)==(buy?280:200));
 }

 for(bool buy:{false,true}){
  int d=buy?1:-1;
  // A link anywhere since the current protected pivot survives intervening swings.
  for(datetime mitigation:{100LL,101LL,150LL,199LL})
   CHECK(CGoldDeVanciEntry::ProtectedMitigationLinked(buy,200,100,!buy,true,false,true,50,mitigation));
  for(datetime mitigation:{99LL,200LL,201LL})
   CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(buy,200,100,!buy,true,false,true,50,mitigation));
  CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(buy,200,0,!buy,true,false,true,50,150));
  CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(buy,200,100,!buy,false,false,true,50,150));
  CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(buy,200,100,!buy,true,true,true,50,150));
  CHECK(!CGoldDeVanciEntry::ProtectedMitigationLinked(buy,200,100,!buy,true,false,true,151,150));
  CMarcoBacktestInstance h;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m_trades.push_back(trade(buy));
  ms.trend=-d;h.m_sim.goldAnchorBar={200};h.m_sim.goldAnchorLow={100};h.m_sim.goldAnchorHigh={100};
  CInducementZone setup;setup.id="setup";setup.isBullish=buy;setup.mitigationTime=200;
  CInducementZone opposite;opposite.id="opp";opposite.isBullish=!buy;opposite.isMitigated=true;opposite.mitigationTime=150;
  ind.m_zones.data={&setup,&opposite};string linked;
  CHECK(h.MitigatingLegFromOpposingInd(&setup,linked));CHECK(linked=="opp");
  // Later structure changes and snapshots cannot change this setup's earlier anchor.
  ms.protected_level_time=190;
  h.m_sim.goldAnchorBar.push_back(300);h.m_sim.goldAnchorLow.push_back(250);h.m_sim.goldAnchorHigh.push_back(250);
  CHECK(h.MitigatingLegFromOpposingInd(&setup,linked));
  h.m_sim.goldAnchorBar.pop_back();h.m_sim.goldAnchorLow.pop_back();h.m_sim.goldAnchorHigh.pop_back();
  h.m_sim.goldAnchorLow[0]=151;h.m_sim.goldAnchorHigh[0]=151;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));
  h.m_sim.goldAnchorLow[0]=100;h.m_sim.goldAnchorHigh[0]=100;opposite.isInducement=false;CHECK(!h.MitigatingLegFromOpposingInd(&setup,linked));
  // Three available zones produce four equal original-volume shares.
  CInducementZone a,b,c,late,invalid;
  int n=0;for(auto z:{&a,&b,&c,&late,&invalid}){z->id=std::to_string(++n);z->isBullish=!buy;z->zoneLow=100+d*30;z->zoneHigh=100+d*30;}
  invalid.isInducement=false;ind.m_zones.data={&a,&b,&c,&invalid};
  h.SnapshotGoldTargets(0,100);CHECK(h.m_trades[0].goldIndTargetCount==3);
  CHECK(!h.m_trades[0].goldFallback.disabled);
  h.ResolveClosedBar(100,100, buy?145:101, buy?99:55, buy?140:60,0,.1);
  eq(h.m_trades[0].tpPlan.remaining,1); // IND allocations exclude R exits even above 4R.
  ind.m_zones.data.push_back(&late);
  late.isMitigated=false;late.mitigationTime=110;h.ApplyGoldIndPartials(170,100+d*5,100+d*5);
  eq(h.m_trades[0].tpPlan.remaining,1); // Zones appearing later cannot alter allocation.
  EntryContext indContext;h.m1LBContext=&indContext;
  n=0;for(auto z:{&a,&b,&c}){
   z->isMitigated=true;z->mitigationTime=200+500*n;
   double price=100+d*(10+n*10);z->zoneLow=z->zoneHigh=price;
   h.ApplyGoldIndPartials(z->mitigationTime+59,price,price);eq(h.m_trades[0].tpPlan.remaining,1-.25*n);
   h.ApplyGoldIndPartials(z->mitigationTime+60,price,price);eq(h.m_trades[0].tpPlan.remaining,1-.25*n);
   for(int j=1;j<=3;j++){
    indContext={z->mitigationTime+60*(j+1),z->mitigationTime+60*j,-d,price};
    h.ApplyGoldIndPartials(indContext.available,price,price);
    if(j<3)eq(h.m_trades[0].tpPlan.remaining,1-.25*n);
   }n++;
   eq(h.m_trades[0].tpPlan.remaining,1-.25*n);CHECK(h.m_trades[0].tpPlan.count==n);
   h.ApplyGoldIndPartials(z->mitigationTime+241,price,price);eq(h.m_trades[0].tpPlan.remaining,1-.25*n);
   CHECK(CMarcoStagedTP::Next(h.m_trades[0].tpPlan)==-1);
  }
  eq(h.m_currentBalance,560);eq(h.m_trades[0].tpPlan.remaining,.25);
  CHECK(!h.m_trades[0].tpPlan.breakeven);CHECK(!CMarcoStagedTP::GivebackEligible(h.m_trades[0].tpPlan));
  // No fixed price target can consume the runner, even far beyond the former fallback.
  double last=0;double far=100+d*100;
  CMarcoStagedTP::Bar(h.m_trades[0].tpPlan,600,far,far,far,far,true,100,true,0,last);
  eq(h.m_trades[0].tpPlan.remaining,.25);
  CHECK(h.CloseForGoldReversal(0,601,far,far));CHECK(!h.m_trades[0].isOpen);eq(h.m_currentBalance,660);
  CHECK(!h.CloseForGoldReversal(0,602,far,far));eq(h.m_currentBalance,660);
  // Stops, including gaps, still close the entire remainder.
  for(double adverse:{10.,15.}){
   auto t=trade(buy);double p=100-d*adverse;
   CMarcoStagedTP::Bar(t.tpPlan,200,p,p,p,p,false,0,false,0,last);
   eq(t.tpPlan.remaining,0);eq(last,p);eq(t.tpPlan.realizedR,-adverse/10);
  }
  // Mitigation in the loss area cannot create a partial or a deferred exit later.
  h.m_trades={trade(buy)};a.isMitigated=false;ind.m_zones.data={&a};h.SnapshotGoldTargets(0,100);
  a.isMitigated=true;a.mitigationTime=150;h.ApplyGoldIndPartials(210,100-d*2,100-d*2);
  h.ApplyGoldIndPartials(211,100+d*2,100+d*2);eq(h.m_trades[0].tpPlan.remaining,1);
  // Cross-timeframe reversal preflights all owners before changing any trade.
  CMarcoBacktestInstance first,second;first.m_tradeTF=1;second.m_tradeTF=5;
  first.m_trades={trade(buy)};second.m_trades={trade(buy)};
  CMarcoBacktestInstance::s_global_trades.clear();first.SyncGlobalTrades();second.SyncGlobalTrades();
  CMarcoBacktestInstance::owners={&first};CHECK(!first.ReverseGoldTrades(!buy,200,100+d*20,100+d*20,"reverse",150));CHECK(first.m_trades[0].isOpen);
  CMarcoBacktestInstance::owners={&first,&second};CHECK(first.ReverseGoldTrades(!buy,200,100+d*20,100+d*20,"reverse",150));
  CHECK(first.m_trades[0].isOpen&&second.m_trades[0].isOpen);CHECK(first.HasGoldIndExit(0)&&second.HasGoldIndExit(0));eq(first.m_currentBalance,500);eq(second.m_currentBalance,500);
 }
 for(int zones=1;zones<=30;zones++)for(int units=1;units<=100;units++){
  double original=units*.01;double lots=CGoldDeVanciExits::PartialLots(original,zones,1,.01,.01);
  CHECK(lots>=0);CHECK(lots<=original/(zones+1)+1e-9);
  if(lots>0){CHECK(original-lots*zones>=.01-1e-9);eq(lots/.01,std::round(lots/.01));}
 }
 eq(CGoldDeVanciExits::PartialLots(4,0,1,.01,.01),0);
 eq(CGoldDeVanciExits::PartialLots(.01,3,1,.01,.01),0);
 eq(CGoldDeVanciExits::PartialLots(1,3,1,.1,.1),.2);
 // No fixed R exits, even with no IND targets: profit follows supporting structures.
 for(bool buy:{false,true}){
  int d=buy?1:-1;CMarcoBacktestInstance h;Ind ind;MS ms;EntryContext context;
  h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;h.m_trades={trade(buy)};h.SnapshotGoldTargets(0,100);
  auto &t=h.m_trades[0];
  for(int r=1;r<=5;r++){
   double p=100+d*r*10;
   h.ResolveClosedBar(100+r*60,p,p,p,p,0,.1);
   context={160+r*60,100+r*60,d,p};h.ApplyGoldStructureFallback(context.available,p,p);
   eq(t.tpPlan.remaining,1);eq(t.goldFallback.peakR,r);CHECK(t.tpPlan.count==0);
  }
  // At peak 5R, an opposite structure at 4.1R has not given back a full R.
  context={600,540,-d,100.0+d*41};h.ApplyGoldStructureFallback(600,context.close,context.close);
  eq(t.tpPlan.remaining,1);CHECK(!t.goldFallback.halfTaken);
  // The first >=1R loss from peak closes half, with no automatic BE movement.
  context={660,600,-d,100.0+d*40};h.ApplyGoldStructureFallback(660,context.close,context.close);
  eq(t.tpPlan.remaining,.5);eq(t.tpPlan.realizedR,2);eq(h.m_currentBalance,580);
  CHECK(t.goldFallback.halfTaken&&t.goldFallback.awaitingAdjacent);CHECK(t.isOpen);
  eq(t.tpPlan.sequence.closed[0],.5);CHECK(!t.tpPlan.breakeven);CHECK(t.tpPlan.count==0);
  h.ApplyGoldStructureFallback(660,context.close,context.close);eq(t.tpPlan.remaining,.5); // Same event cannot close twice.
  h.ApplyGoldStructureFallback(670,context.close,context.close);eq(t.tpPlan.remaining,.5); // No new structure.
  // The second opposing structure holds; the third moves SL to entry without closing.
  context={720,660,-d,100.0+d*45};h.ApplyGoldStructureFallback(720,context.close,context.close);
  eq(t.tpPlan.remaining,.5);eq(h.m_currentBalance,580);CHECK(t.isOpen&&t.goldFallback.consecutiveOpposing==2);
  h.ApplyGoldStructureFallback(720,context.close,context.close);CHECK(t.goldFallback.consecutiveOpposing==2);
  context={780,720,-d,100.0+d*45};h.ApplyGoldStructureFallback(780,context.close,context.close);
  eq(t.tpPlan.remaining,.5);eq(t.tpPlan.sequence.closed[1],0);eq(t.realizedProfit,80);
  CHECK(t.isOpen&&h.m_wins==0&&h.m_losses==0);eq(t.closePrice,0);CHECK(t.closeTime==0);
  CHECK(t.tpPlan.breakeven&&t.tpPlan.sequence.time[1]==780);eq(CMarcoStagedTP::Stop(t.tpPlan),100);
  eq(t.tpPlan.sequence.price[1],100);eq(h.m_currentBalance,580);
  h.ApplyGoldStructureFallback(780,context.close,context.close);CHECK(h.m_wins==0);eq(t.tpPlan.remaining,.5);
  // The remainder closes only when the actual entry-price stop is subsequently hit.
  h.ResolveClosedBar(800,100,100,100,100,0,.1);CHECK(!t.isOpen&&h.m_wins==1);
  eq(t.tpPlan.remaining,0);eq(t.realizedProfit,80);eq(h.m_currentBalance,580);
  // Supporting structure interrupts adjacency. Never take repeated halves afterwards.
  h.m_trades={trade(buy)};h.SnapshotGoldTargets(0,100);auto &q=h.m_trades[0];
  CGoldDeVanciExits::ObservePeak(q.tpPlan,q.goldFallback,100+d*40);
  context={300,240,-d,100.0+d*30};h.ApplyGoldStructureFallback(300,context.close,context.close);eq(q.tpPlan.remaining,.5);
  context={360,300,d,100.0+d*25};h.ApplyGoldStructureFallback(360,context.close,context.close);
  CHECK(!q.goldFallback.awaitingAdjacent);eq(q.tpPlan.remaining,.5);
  for(int e=0;e<3;e++){context={420+e*60,360+e*60,-d,100.0+d*10};h.ApplyGoldStructureFallback(context.available,context.close,context.close);eq(q.tpPlan.remaining,.5);}
  CHECK(h.CloseForGoldReversal(0,700,100+d*20,100+d*20));eq(q.tpPlan.remaining,0);
  // An actual IND profit disables a pending third-structure protection; same-clock IND takes priority.
  for(bool afterHalf:{false,true}){
   h.m_trades={trade(buy)};auto &x=h.m_trades[0];CInducementZone zone;
   zone.id="target";zone.isBullish=!buy;zone.zoneHigh=zone.zoneLow=100+d*30;
   CInducementZone second=zone;second.id="second";ind.m_zones.data={&zone,&second};h.SnapshotGoldTargets(0,100);
   CHECK(x.goldIndTargetCount==2);CHECK(!x.goldFallback.disabled);
   CGoldDeVanciExits::ObservePeak(x.tpPlan,x.goldFallback,100+d*40);
   if(afterHalf){context={200,140,-d,100.0+d*30};h.ApplyGoldStructureFallback(200,context.close,context.close);eq(x.tpPlan.remaining,.5);}
   zone.isMitigated=true;zone.mitigationTime=240;
   h.ApplyGoldIndPartials(300,100+d*20,100+d*20);CHECK(!x.goldFallback.disabled);
   for(int j=1;j<=3;j++){context={300+j*60,240+j*60,-d,100.0+d*20};h.ApplyGoldIndPartials(context.available,context.close,context.close);}
   CHECK(x.goldFallback.disabled);CHECK(!x.goldFallback.awaitingAdjacent);
   double remaining=x.tpPlan.remaining;CHECK(remaining<(afterHalf?.5:1.));
   context={300,240,-d,100.0+d*20};h.ApplyGoldStructureFallback(300,context.close,context.close);eq(x.tpPlan.remaining,remaining);
   context={360,300,-d,100.0+d*10};h.ApplyGoldStructureFallback(360,context.close,context.close);eq(x.tpPlan.remaining,remaining);
   context={420,360,-d,100.0+d*10};h.ApplyGoldStructureFallback(420,context.close,context.close);eq(x.tpPlan.remaining,remaining);
   ind.m_zones.data.clear();
  }
  // A mitigation that books no profitable lots must not suppress the fallback.
  h.m_trades={trade(buy)};auto &x=h.m_trades[0];CInducementZone zone;
  zone.id="unpaid";zone.isBullish=!buy;zone.zoneHigh=zone.zoneLow=100+d*30;ind.m_zones.data={&zone};h.SnapshotGoldTargets(0,100);
  zone.isMitigated=true;zone.mitigationTime=200;h.ApplyGoldIndPartials(260,100-d,100-d);
  CHECK(!x.goldFallback.disabled);CGoldDeVanciExits::ObservePeak(x.tpPlan,x.goldFallback,100+d*40);
  context={300,240,-d,100.0+d*30};h.ApplyGoldStructureFallback(300,context.close,context.close);eq(x.tpPlan.remaining,.5);
  // Stops, including opening gaps, close the remaining position normally.
  double stopGap=100-d*15;h.ResolveClosedBar(310,stopGap,stopGap,stopGap,stopGap,0,.1);eq(x.tpPlan.remaining,0);CHECK(!x.isOpen);
 }
 // First fill requires positive profit and peak-minus-close >=1R, for buys and sells.
 for(bool buy:{false,true})for(double current:{-1.,0.,.5,1.,1.01,2.}){
  auto t=trade(buy);int d=buy?1:-1;CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*20);
  int action=CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,-d,260,
                    100+d*current*10,100+d*current*10,4,.01,.01);
  CHECK((action==1)==(current>0&&current<=1));CHECK(!t.tpPlan.breakeven);
 }
 for(bool buy:{false,true}){
  int d=buy?1:-1;auto t=trade(buy);double p=100+d*20;
  CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*30);
  // Pre-entry structures, future events and non-structure labels never trigger an exit.
  for(datetime event:{99LL,260LL,300LL})CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,event,-d,260,p,p,4,.01,.01)==0);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,0,260,p,p,4,.01,.01)==0);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,-d,260,p,100-d,4,.01,.01)==0); // Execution gap into loss.
  CHECK(!t.goldFallback.halfTaken);
  // Half-volume rounds down; if either half would violate minimum volume, no close.
  for(double lots:{.01,.03,.07,1.}){
   auto x=trade(buy);CGoldDeVanciExits::ObservePeak(x.tpPlan,x.goldFallback,100+d*30);
   int action=CGoldDeVanciExits::StructureFallback(x.tpPlan,x.goldFallback,100,200,-d,260,p,p,lots,.01,.01);
   CHECK((action==1)==(lots>=.02));
   if(action){double closed=lots*(1-x.tpPlan.remaining);CHECK(closed<=lots*.5+1e-9);eq(closed/.01,std::round(closed/.01));CHECK(lots*x.tpPlan.remaining>=.01-1e-9);}
  }
  // Profit-only stop adjustment cancels when the third event is in the SL area.
  t=trade(buy);CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*30);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,-d,260,p,p,4,.01,.01)==1);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,300,-d,360,p,p,4,.01,.01)==0);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,400,-d,460,100-d,100-d,4,.01,.01)==0);
  eq(t.tpPlan.remaining,.5);CHECK(!t.goldFallback.awaitingAdjacent);
  // A supporting structure after either the first or second opposition cancels the sequence.
  for(int interruptAt:{2,3}){
   auto x=trade(buy);CGoldDeVanciExits::ObservePeak(x.tpPlan,x.goldFallback,100+d*30);
   CHECK(CGoldDeVanciExits::StructureFallback(x.tpPlan,x.goldFallback,100,200,-d,260,p,p,4,.01,.01)==1);
   if(interruptAt==3)CHECK(CGoldDeVanciExits::StructureFallback(x.tpPlan,x.goldFallback,100,300,-d,360,p,p,4,.01,.01)==0);
   CHECK(CGoldDeVanciExits::StructureFallback(x.tpPlan,x.goldFallback,100,400,d,460,p,p,4,.01,.01)==0);
   CHECK(!x.goldFallback.awaitingAdjacent&&x.goldFallback.consecutiveOpposing==0);
   for(int n=5;n<=8;n++)CHECK(CGoldDeVanciExits::StructureFallback(x.tpPlan,x.goldFallback,100,n*100,-d,n*100+60,p,p,4,.01,.01)==0);
   eq(x.tpPlan.remaining,.5);
  }
  // An IND partial after the second opposition cancels the pending third stop adjustment.
  auto paid=trade(buy);CGoldDeVanciExits::ObservePeak(paid.tpPlan,paid.goldFallback,100+d*30);
  CHECK(CGoldDeVanciExits::StructureFallback(paid.tpPlan,paid.goldFallback,100,200,-d,260,p,p,4,.01,.01)==1);
  CHECK(CGoldDeVanciExits::StructureFallback(paid.tpPlan,paid.goldFallback,100,300,-d,360,p,p,4,.01,.01)==0);
  CGoldDeVanciExits::Fill(paid.tpPlan,.1,p,380,false);
  CHECK(CGoldDeVanciExits::StructureFallback(paid.tpPlan,paid.goldFallback,100,400,-d,460,p,p,4,.01,.01)==0);
  eq(paid.tpPlan.remaining,.4);CHECK(paid.goldFallback.disabled&&paid.goldFallback.consecutiveOpposing==0);
  // Sell peak uses Ask; entry-edge truncation excludes pre-entry extremes.
  CMarcoBacktestInstance h;h.m_trades={trade(buy)};auto &edge=h.m_trades[0];edge.edgeIntrabar=true;
  edge.edgeBid=buy?100:98;edge.edgeHigh=buy?105:99;edge.edgeLow=buy?99:93;
  h.ResolveClosedBar(100,100,200,0,buy?102:96,buy?0:2,.1);
  eq(edge.goldFallback.peakR,.5);eq(edge.tpPlan.remaining,1);
 }
 // Third-structure protection must never loosen a better existing stop.
 for(bool buy:{false,true}){
  int d=buy?1:-1;auto t=trade(buy);double p=100+d*20;
  CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*30);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,-d,260,p,p,4,.01,.01)==1);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,300,-d,360,p,p,4,.01,.01)==0);
  CMarcoStagedTP::TightenStop(t.tpPlan,100+d*5);t.tpPlan.extensionTime=370;
  double realized=t.tpPlan.realizedR;
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,400,-d,460,p,p,4,.01,.01)==2);
  eq(t.tpPlan.remaining,.5);eq(t.tpPlan.realizedR,realized);eq(CMarcoStagedTP::Stop(t.tpPlan),100+d*5);
  CHECK(t.tpPlan.extensionTime==370);eq(t.tpPlan.sequence.closed[1],0);
 }
 // Continuous structures since the first opening defer exactly one distinct mitigation.
 for(bool buy:{false,true})for(bool planned:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;
  CMarcoBacktestInstance::owners={&h};CMarcoBacktestInstance::s_global_trades.clear();
  h.m_trades={trade(buy)};h.m_htf_lbs={Cached{}};h.m_htf_lbs[0].isBullish=!buy;
  auto &t=h.m_trades[0];int d=buy?1:-1;double price=100+d*20;
  if(planned){t.goldIndTargets="|first|";t.goldIndTargetCount=3;}
  CHECK(h.DeferGoldReversal(0,260,price,price));CHECK(t.isOpen&&t.goldReversalDeferred);
  eq(t.tpPlan.remaining,1);CHECK(!t.goldFallback.disabled&&h.HasGoldIndExit(0));CHECK(context.openedSeen==100);
  double balance=h.m_currentBalance,remaining=t.tpPlan.remaining;
  CHECK(h.DeferGoldReversal(0,300,price,price));eq(h.m_currentBalance,balance);
  h.m_htf_lbs[0].id="IND_ENTRY_second";
  CHECK(h.DeferGoldReversal(0,300,price,price));eq(t.tpPlan.remaining,remaining); // Same physical mitigation.
  context.mitigation=300;h.m_htf_lbs[0].id="IND_ENTRY_first";
  CHECK(h.DeferGoldReversal(0,360,price,price)); // Same zone recross cannot unlock.
  h.m_htf_lbs[0].id="IND_ENTRY_second";
  CHECK(!h.DeferGoldReversal(0,360,price,price));
  CHECK(h.ReverseGoldTrades(!buy,360,price,price,"second",300));CHECK(t.isOpen&&h.HasGoldIndExit(0));eq(t.tpPlan.remaining,1);
 }
 for(bool buy:{false,true}){
  // Unplanned deferral halves the remaining volume, whereas a planned slice
  // retains its original N+1 allocation after earlier profit-taking.
  for(bool planned:{false,true}){
   CMarcoBacktestInstance h;h.m_trades={trade(buy)};auto &t=h.m_trades[0];
   t.tpPlan.remaining=.6;
   if(planned){t.goldIndTargets="|first|";t.goldIndTargetCount=3;}
   double price=buy?120:80;h.PartialForDeferredGoldReversal(0,"first",200,260,price,price);
   eq(t.tpPlan.remaining,.6);CHECK(h.HasGoldIndExit(0));
  }
  CMarcoBacktestInstance h,older;EntryContext context;h.m1LBContext=&context;
  h.m_tradeTF=3;older.m_tradeTF=1;CMarcoBacktestInstance::owners={&h,&older};
  CMarcoBacktestInstance::s_global_trades.clear();h.m_trades={trade(buy)};older.m_trades={trade(buy)};
  older.m_trades[0].openTime=70;older.SyncGlobalTrades();h.m_htf_lbs={Cached{}};h.m_htf_lbs[0].isBullish=!buy;
  int d=buy?1:-1;double price=100+d*20;
  // Preflight every owner before booking any partial.
  CMarcoBacktestInstance::owners={&h};CHECK(h.DeferGoldReversal(0,260,price,price));
  CHECK(!h.m_trades[0].goldReversalDeferred);eq(h.m_currentBalance,500);
  CMarcoBacktestInstance::owners={&h,&older};context.foundMitigation=false;
  CHECK(h.DeferGoldReversal(0,260,price,price));CHECK(!h.m_trades[0].goldReversalDeferred);
  context.foundMitigation=true;
  for(int count:{-1,0}){context.supporting=count;CHECK(!h.DeferGoldReversal(0,260,price,price));eq(h.m_currentBalance,500);}
  context.supporting=3;h.m_trades[0].goldIndPaidMitigations="|200|";
  CHECK(h.DeferGoldReversal(0,260,price,price));CHECK(context.openedSeen==70);
  eq(h.m_trades[0].tpPlan.remaining,1);eq(older.m_trades[0].tpPlan.remaining,1);CHECK(older.HasGoldIndExit(0));
  CHECK(h.m_trades[0].goldReversalDeferred); // Already-paid mitigation holds without paying twice.
  for(bool minimum:{false,true}){
   h.m_trades={trade(buy)};if(minimum)h.m_trades[0].lots=.01;
   h.PartialForDeferredGoldReversal(0,"first",200,260,minimum?price:100-d,minimum?price:100-d);
   auto &t=h.m_trades[0];CHECK(t.goldReversalDeferred);eq(t.tpPlan.remaining,1);
   CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*40);
   context.available=300;context.eventTime=240;context.direction=-d;context.close=100+d*20;
   h.ApplyGoldStructureFallback(300,context.close,context.close);eq(t.tpPlan.remaining,1);
   double stop=100-d*15;h.ResolveClosedBar(310,stop,stop,stop,stop,0,.1);CHECK(!t.isOpen);
  }
 }

 // Qualified sweeps exit on the first matching structure. Existing sweep
 // guardrails, profitability, lot limits and half/full staging remain intact.
 for(bool buy:{false,true})for(int mode=0;mode<7;mode++){
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};
  auto &t=h.m_trades[0];int d=buy?1:-1;double price=100+d*20;
  context.sweep={120,200,150,buy?130.:70.,-d};context.sweep.singleStructure=true;
  context.available=200;context.eventTime=190;context.direction=-d;context.close=price;
  if(mode==1)h.sweepIndBlocked=true;
  if(mode==2)h.m_enableSLSweptExits=false;
  if(mode==3){price=100-d;context.close=price;}
  if(mode==4)t.lots=.01;
  if(mode==5)context.direction=d;
  if(mode==6)t.goldSweepExit.halfTaken=true;
  h.ApplyGoldSweepExits(200,201,price,price);
  double expected=mode==0?.5:mode==6?0:1;
  eq(t.tpPlan.remaining,expected);
  if(mode==0){CHECK(t.goldSweepExit.count==1);eq(CMarcoStagedTP::Stop(t.tpPlan),100);}
  h.ApplyGoldSweepExits(200,202,price,price);eq(t.tpPlan.remaining,expected);
 }
 // Every IND partial uses executable BID/ASK and ORIGINAL risk, including
 // deferred-reversal shares. Payment waits for structures and at least 1R.
 for(bool buy:{false,true})for(double reward:{-1.,0.,.5,.999999,1.,1.5})for(bool deferred:{false,true}){
  int d=buy?1:-1;double fill=100+d*10*reward;
  CMarcoBacktestInstance h;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m_trades={trade(buy)};
  auto &t=h.m_trades[0];t.goldIndTargets="|threshold|";t.goldIndTargetCount=1;
  t.tpPlan.protectedSL=100-d; // Tightened SL must not shrink the 10-point original risk.
  CInducementZone z;z.id="threshold";z.isBullish=!buy;z.isMitigated=true;z.mitigationTime=200;
  z.zoneHigh=z.zoneLow=100+d*10*reward;ind.m_zones.data={&z};EntryContext ctx;h.m1LBContext=&ctx;
  double bid=buy?fill:fill-.5,ask=buy?fill+.5:fill;
  if(deferred)h.PartialForDeferredGoldReversal(0,z.id,200,260,bid,ask);
  else h.ApplyGoldIndPartials(260,bid,ask);
  eq(t.tpPlan.remaining,1);
  for(int j=1;j<=3;j++){
   ctx={260+j*60,200+j*60,-d,fill-(buy?0:.5)};
   h.ApplyGoldIndPartials(ctx.available,bid,ask);
  }
  bool paid=reward>=1;
  eq(t.tpPlan.remaining,paid?.5:1);CHECK(t.goldFallback.disabled==paid);
  CHECK((!t.goldIndPaidMitigations.empty())==paid);
  eq(h.m_currentBalance,paid?500+20*reward:500);
  if(!deferred&&!paid){h.ApplyGoldIndPartials(300,100+d*20,100+d*20);eq(t.tpPlan.remaining,1);}
  if(deferred)CHECK(t.goldReversalDeferred); // Deferral still holds; no sub-1R payment.
 }
 // The screenshot's early SELL partial: 3.536 profit vs 24.516 original risk.
 {
  SMarcoTPPlan p;CHECK(CGoldDeVanciExits::Build(p,false,3547.110,3571.626));
  CHECK(!CGoldDeVanciExits::IndPartialReady(p,3543.574));
  CHECK(CGoldDeVanciExits::IndPartialReady(p,3522.594));
 }
 // Each sweep requires two structures: first sweep pays half of the remainder
 // and protects it at BE; the next distinct sweep closes the runner.
 for(bool buy:{false,true})for(bool partial:{false,true}){
  int d=buy?1:-1;double p=100+d*20;
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};
  auto &t=h.m_trades[0];if(partial){CGoldDeVanciExits::Fill(t.tpPlan,.25,p,150,false);t.goldFallback.disabled=true;}
  context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};
  double remaining=t.tpPlan.remaining;
  h.ApplyGoldSweepExits(200,201,p,p);eq(t.tpPlan.remaining,remaining);CHECK(t.goldSweepExit.count==1);
  h.ApplyGoldSweepExits(200,201,p,p);eq(t.tpPlan.remaining,remaining);CHECK(t.goldSweepExit.count==1);
  context={300,240,-d,p};h.ApplyGoldSweepExits(300,302,p,p);
  CHECK(t.isOpen&&t.closeTime==0&&h.m_wins==0);eq(t.tpPlan.remaining,remaining/2);
  CHECK(t.tpPlan.kind[t.tpPlan.count-1]==4);eq(t.tpPlan.closed[t.tpPlan.count-1],remaining/2);
  eq(CMarcoStagedTP::Stop(t.tpPlan),100);eq(t.tpPlan.initialSL,buy?90:110);
  CHECK(t.goldSweepExit.halfTaken&&t.goldSweepExit.paidSweep==120&&t.goldFallback.disabled);
  eq(h.m_currentBalance,500+remaining*40);eq(t.realizedProfit,remaining*40);
  CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*40);
  h.ApplyGoldStructureFallback(300,p,p,302);eq(t.tpPlan.remaining,remaining/2);
  h.ApplyGoldSweepExits(300,302,p,p);eq(t.tpPlan.remaining,remaining/2);
  // Reprinting the paid source with a later availability cannot count twice.
  context={400,340,-d,p};context.sweep={120,400,110,buy?130.:70.,-d};h.ApplyGoldSweepExits(400,401,p,p);
  context={500,440,-d,p};h.ApplyGoldSweepExits(500,501,p,p);eq(t.tpPlan.remaining,remaining/2);
  // A supporting structure cancels only the new pending sequence.
  context={600,540,-d,p};context.sweep={520,600,510,buy?130.:70.,-d};h.ApplyGoldSweepExits(600,601,p,p);
  context={700,640,d,p};h.ApplyGoldSweepExits(700,701,p,p);CHECK(!t.goldSweepExit.active&&t.goldSweepExit.halfTaken);
  context={800,740,-d,p};context.sweep={720,800,710,buy?130.:70.,-d};h.ApplyGoldSweepExits(800,801,p,p);
  context={900,840,-d,p};h.ApplyGoldSweepExits(900,902,p,p);
  CHECK(!t.isOpen&&t.closeTime==902&&h.m_wins==1);eq(t.tpPlan.remaining,0);
  eq(t.tpPlan.closed[t.tpPlan.count-1],remaining/2);eq(h.m_currentBalance,500+remaining*80);
  h.ApplyGoldSweepExits(300,302,p,p);CHECK(h.m_wins==1);
  for(int mode:{0,1,2}){
   h.m_trades={trade(buy)};auto &x=h.m_trades[0];
   context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};h.ApplyGoldSweepExits(200,201,p,p);
   context={300,240,mode==0?d:-d,mode==1?100.-d:p};
   h.ApplyGoldSweepExits(300,301,mode==2?100-d:p,mode==2?100-d:p);
   CHECK(x.isOpen&&!x.goldSweepExit.active);eq(x.tpPlan.remaining,1);
   context={400,340,-d,p};h.ApplyGoldSweepExits(400,401,p,p);eq(x.tpPlan.remaining,1);
  }
  // Entry stamped at the first tick still participates in that candle's actual stop.
  h.m_trades={trade(buy)};h.m_trades[0].openTime=105;h.m_trades[0].goldEntryBar=100;
  double stopped=100-d*15;h.ResolveClosedBar(100,100,MathMax(100.,stopped),MathMin(100.,stopped),stopped,0,.1);
  CHECK(!h.m_trades[0].isOpen);
  // Trades opened on/after the confirmation cannot inherit its pre-entry sequence.
  auto x=trade(buy);x.openTime=200;SGoldSweepSignal signal={120,200,110,100.,-d};
  CHECK(!CGoldDeVanciExits::SweepExit(x.tpPlan,x.goldSweepExit,x.openTime,signal,140,-d,200,201,p,p,x.lots,.01,.01));
  CHECK(!x.goldSweepExit.active);
 }
 // Broker rounding preserves a runner; a minimum-lot trade cannot be fully
 // closed by the first sweep. BE remains an executable stop on either side.
 for(bool buy:{false,true})for(double lots:{.01,.03,.04})for(bool tightened:{false,true}){
  int d=buy?1:-1;double p=100+d*20;
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};
  auto &t=h.m_trades[0];t.lots=lots;
  if(tightened)CMarcoStagedTP::TightenStop(t.tpPlan,100+d*5);
  context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};h.ApplyGoldSweepExits(200,201,p,p);
  context={300,240,-d,p};h.ApplyGoldSweepExits(300,301,p,p);
  CHECK(t.isOpen);
  if(lots==.01){eq(t.tpPlan.remaining,1);CHECK(!t.goldSweepExit.halfTaken);continue;}
  eq(t.tpPlan.remaining,lots==.03?2./3:.5);
  double stop=tightened?100+d*5:100;
  eq(CMarcoStagedTP::Stop(t.tpPlan),stop);
  h.ResolveClosedBar(400,stop,stop,stop,stop,0,.1);
  CHECK(!t.isOpen&&t.goldStopped);eq(t.tpPlan.remaining,0);
 }
 // Stage two still obeys its independent exit guard and profit checks.
 for(bool buy:{false,true})for(int blocked:{0,1,2}){
  int d=buy?1:-1;double p=100+d*20;
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};
  auto &t=h.m_trades[0];
  context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};h.ApplyGoldSweepExits(200,201,p,p);
  context={300,240,-d,p};h.ApplyGoldSweepExits(300,301,p,p);eq(t.tpPlan.remaining,.5);
  context={400,340,-d,p};context.sweep={320,400,310,buy?130.:70.,-d};h.ApplyGoldSweepExits(400,401,p,p);
  h.sweepIndBlocked=blocked==0;
  context={500,440,-d,blocked==1?100:p};
  h.ApplyGoldSweepExits(500,501,blocked==2?100:p,blocked==2?100:p);
  CHECK(t.isOpen&&!t.goldSweepExit.active&&t.goldSweepExit.halfTaken);eq(t.tpPlan.remaining,.5);
 }
 // Linked IND blocks both arming and the second-structure payment, permanently.
 for(bool buy:{false,true})for(bool blockAtConfirmation:{false,true}){
  int d=buy?1:-1;double p=100+d*20;
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};
  context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};
  h.sweepIndBlocked=blockAtConfirmation;h.ApplyGoldSweepExits(200,201,p,p);
  CHECK(h.m_trades[0].goldSweepExit.active==!blockAtConfirmation);
  context={300,240,-d,p};h.sweepIndBlocked=true;h.ApplyGoldSweepExits(300,301,p,p);
  CHECK(h.m_trades[0].isOpen&&!h.m_trades[0].goldSweepExit.active);
  h.sweepIndBlocked=false;context={400,340,-d,p};h.ApplyGoldSweepExits(400,401,p,p);
  CHECK(h.m_trades[0].isOpen);eq(h.m_trades[0].tpPlan.remaining,1);
 }

 // Exit guardrails are independent of entry guardrails, including a link found later.
 for(bool buy:{false,true})for(bool entryGuard:{false,true})for(bool exitGuard:{false,true})
 for(bool blockEarly:{false,true})for(bool profitable:{false,true}){
  int d=buy?1:-1;double p=100+d*(profitable?20:-2);
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};
  h.m_slsweptEntryGuardrails=entryGuard;h.m_slsweptExitGuardrails=exitGuard;
  context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};
  h.sweepIndBlocked=blockEarly;h.ApplyGoldSweepExits(200,201,p,p);
  CHECK(h.m_trades[0].isOpen); // Guardrail bypass does not change second-structure timing.
  context={300,240,-d,p};h.sweepIndBlocked=true;h.ApplyGoldSweepExits(300,301,p,p);
  CHECK(h.m_trades[0].isOpen);
  eq(h.m_trades[0].tpPlan.remaining,(exitGuard||!profitable)?1:.5);
 }
 // Disabled sweep trading leaves the pre-existing 3-structure fallback and SL active.
 for(bool buy:{false,true}){
  int d=buy?1:-1;double p=100+d*20;
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(buy)};h.m_enableSLSweptExits=false;
  auto &t=h.m_trades[0];CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*40);
  context={200,140,-d,p};context.sweep={120,200,110,buy?130.:70.,-d};
  h.ApplyGoldSweepExits(200,201,p,p);CHECK(!t.goldSweepExit.active);
  h.ApplyGoldStructureFallback(200,p,p,201);eq(t.tpPlan.remaining,.5);
  context={300,240,-d,p};h.ApplyGoldSweepExits(300,301,p,p);h.ApplyGoldStructureFallback(300,p,p,301);
  CHECK(t.isOpen);eq(t.tpPlan.remaining,.5);
  context={400,340,-d,p};h.ApplyGoldStructureFallback(400,p,p,401);CHECK(t.isOpen);eq(t.tpPlan.remaining,.5);eq(CMarcoStagedTP::Stop(t.tpPlan),100);CHECK(t.tpPlan.sequence.time[1]==401);
  h.m_trades={trade(buy)};double stop=100-d*15;
  h.ResolveClosedBar(200,stop,stop,stop,stop,0,.1);CHECK(!h.m_trades[0].isOpen&&h.m_trades[0].goldStopped);
 }
 // Entry switch and the new proximity veto cannot disable an enabled sweep close.
 for(bool entries:{false,true})for(bool exits:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;h.m_trades={trade(true)};
  h.m_enableSLSweptEntries=entries;h.m_enableSLSweptExits=exits;h.sweepNearIndBlocked=true;
  context={200,140,-1,120};context.sweep={120,200,110,130,-1};h.ApplyGoldSweepExits(200,201,120,120);
  context={300,240,-1,120};h.ApplyGoldSweepExits(300,301,120,120);
  CHECK(h.m_trades[0].isOpen);eq(h.m_trades[0].tpPlan.remaining,exits?.5:1);
 }



 // A protected pivot becomes the drop reference only for its adjacent opposing
 // run. A supporting structure discards the old candidate reference.
 for(int d:{-1,1})for(bool missing:{false,true}){
  auto t=trade(d==1);SGoldIndExit state{};state.active=true;state.mitigation=200;state.available=260;
  double ref=100+d*30,fill=100+d*25;
  CHECK(!CGoldDeVanciExits::IndExitConfirmed(t.tpPlan,state,260,-d,320,fill,fill,ref));
  CHECK(state.firstOpposing==260);
  CHECK(!CGoldDeVanciExits::IndExitConfirmed(t.tpPlan,state,320,d,380,fill,fill,100+d*80));CHECK(state.count==0);
  CHECK(state.firstOpposing==0);eq(state.protectedReference,0);
  double newRef=missing?0:100+d*40;
  CHECK(!CGoldDeVanciExits::IndExitConfirmed(t.tpPlan,state,380,-d,440,fill,fill,newRef));
  CHECK(CGoldDeVanciExits::IndExitConfirmed(t.tpPlan,state,440,-d,500,fill,fill,100+d*80)==!missing);
  eq(state.protectedReference,newRef);CHECK(state.firstOpposing==380);
  CHECK(CGoldDeVanciExits::IndExitConfirmed(t.tpPlan,state,500,-d,560,fill,fill,100+d*80));
 }
 // Every dropdown choice uses the original risk and executable fill, once per trade.
 for(int mode=0;mode<3;mode++)for(int d:{-1,1})for(double remaining:{1.,.5}){
  CGoldDeVanciExits::ConfigureOneRDrop((ENUM_GOLD_ONE_R_DROP)mode);
  auto t=trade(d==1);t.tpPlan.remaining=remaining;
  CGoldDeVanciExits::ObservePeak(t.tpPlan,t.goldFallback,100+d*30);
  int action=CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,-d,260,100+d*20,100+d*20,4,.01,.01);
  CHECK(action==(mode==0?1:mode==1?2:3));
  eq(t.tpPlan.remaining,mode==1?remaining:remaining/2);
  eq(t.tpPlan.realizedR,mode==1?0:remaining);
  eq(CMarcoStagedTP::Stop(t.tpPlan),mode==0?100-d*10:100);
  CHECK(t.tpPlan.sequence.time[0]==260);
  CHECK(CGoldDeVanciExits::StructureFallback(t.tpPlan,t.goldFallback,100,200,-d,260,100+d*20,100+d*20,4,.01,.01)==0);
 }
 // IND confirmation is independent of the dropdown and applies to later zones,
 // entry-time shares and full opposite-entry exits, identically for BUY/SELL.
 for(int mode=0;mode<3;mode++)for(int d:{-1,1})for(int kind=0;kind<3;kind++)for(bool drop:{false,true}){
  CGoldDeVanciExits::ConfigureOneRDrop((ENUM_GOLD_ONE_R_DROP)mode);
  CMarcoBacktestInstance h;Ind ind;MS ms;EntryContext ctx;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&ctx;h.m_trades={trade(d==1)};
  auto &t=h.m_trades[0];if(kind==1){t.goldIndTargets="|later|";t.goldIndTargetCount=3;}
  double peak=100+d*30,fill=100+d*(drop?20:25);
  h.QueueGoldIndExit(0,"later",200,260,peak,peak,kind==2);
  CHECK(h.HasGoldIndExit(0));eq(t.tpPlan.remaining,1);
  ctx={260,200,-d,fill};h.ApplyGoldIndPartials(260,fill,fill);CHECK(t.goldIndExits[0].count==0); // Mitigating structure excluded.
  ctx={320,260,-d,fill};ctx.protectedPrice=peak;h.ApplyGoldIndPartials(320,fill,fill);eq(t.tpPlan.remaining,1);
  h.ApplyGoldIndPartials(320,fill,fill);CHECK(t.goldIndExits[0].count==1);
  h.ApplyGoldStructureFallback(320,fill,fill);eq(t.tpPlan.remaining,1); // Cannot bypass the wait.
  ctx={380,320,-d,fill};ctx.protectedPrice=100+d*80;h.ApplyGoldIndPartials(380,fill,fill);
  if(!drop){eq(t.tpPlan.remaining,1);ctx={440,380,-d,fill};h.ApplyGoldIndPartials(440,fill,fill);}
  double remaining=kind==2?0:kind==1?.75:.5;
  eq(t.tpPlan.remaining,remaining);CHECK(!h.HasGoldIndExit(0));eq(t.goldIndExits[0].protectedReference,peak);
  CHECK(t.isOpen==(kind!=2));CHECK(t.tpPlan.breakeven==false); // Dropdown does not alter IND exits.
  h.ApplyGoldIndPartials(ctx.available,fill,fill);eq(t.tpPlan.remaining,remaining);
 }
 CGoldDeVanciExits::ConfigureOneRDrop(GOLD_ONE_R_CLOSE_HALF);
 for(int d:{-1,1}){
  CMarcoBacktestInstance h;Ind ind;MS ms;EntryContext ctx;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&ctx;h.m_trades={trade(d==1)};
  auto &t=h.m_trades[0];CInducementZone z;z.id="new";z.isBullish=d==-1;z.qualifiedTime=180;
  z.isMitigated=true;z.mitigationTime=200;z.zoneLow=z.zoneHigh=100+d*20;ind.m_zones.data={&z};
  double p=100+d*20;
  h.ApplyGoldIndPartials(259,p,p);CHECK(!h.HasGoldIndExit(0));
  h.ApplyGoldIndPartials(260,p,p);CHECK(h.HasGoldIndExit(0));CHECK(t.goldIndTargetCount==0);
  ctx={320,260,-d,p};h.ApplyGoldIndPartials(320,p,p);CHECK(t.goldIndExits[0].count==1);
  ctx={380,320,d,p};h.ApplyGoldIndPartials(380,p,p);CHECK(t.goldIndExits[0].count==0);
  for(int j=1;j<=3;j++){ctx={380+j*60,320+j*60,-d,p};h.ApplyGoldIndPartials(ctx.available,p,p);if(j<3)eq(t.tpPlan.remaining,1);}
  eq(t.tpPlan.remaining,.5); // Later-qualified valid zone receives half the remainder.
  // Already pending partial is upgraded to full reversal intent without a fill.
  h.m_trades={trade(d==1)};h.QueueGoldIndExit(0,"full",200,260,p,p);
  h.QueueGoldIndExit(0,"full",200,300,p,p,true);CHECK(h.m_trades[0].goldIndExits.size()==1);
  CHECK(h.m_trades[0].goldIndExits[0].fullExit);eq(h.m_trades[0].tpPlan.remaining,1);
 }
 std::cout<<checks<<" Gold protected-pivot / IND exit checks passed\n";
}
''')
with tempfile.TemporaryDirectory(prefix='gold_ind_exits_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text('\n'.join(parts))
 subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe','-std=c++17',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
