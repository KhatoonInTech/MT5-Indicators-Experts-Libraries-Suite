"""Execute Gold sweep-entry, prevention, owner selection and first-tick methods."""
from pathlib import Path
import subprocess, tempfile, re

root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_ind_exit_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("parts.append(r'''\n};",1)[0],str(adapter),'exec'),env)
parts=env['parts'];method=env['method'];engine=env['engine']
support=r'''
enum {COPY_TICKS_ALL=1};
struct Filter {
 bool pivotBlock=false,priceBlock=false;int pivotChecks=0,priceChecks=0;
 template<class...T>bool SkipPivot(T&&...){pivotChecks++;return pivotBlock;}
 template<class...T>bool SkipPrice(T&&...){priceChecks++;return priceBlock;}
};
struct SMarcoIndWait {};struct SMarcoOpposingLBWait {};
struct CMarcoIndEntryFilter {static void Reset(SMarcoIndWait&){};};
struct CMarcoOpposingLBEntryFilter {static void Reset(SMarcoOpposingLBWait&){};};
bool profitCalculation=true;double mockTarget=0;double anchorUsed=0;int brokerReject=0,tickReads=0;
bool OrderCalcProfit(int side,string,double lots,double entry,double exit,double &profit){profit=(side==ORDER_TYPE_BUY?1:-1)*(exit-entry)*lots;return profitCalculation;}
struct CGoldEntryCandleSL {static bool SweepStop(string,bool buy,double,double anchor,double &sl){anchorUsed=anchor;sl=anchor+(buy?-2:2);return true;}};
struct CMarcoBrokerExecution {template<class...T>static int Rejection(T...){return brokerReject;}};
std::vector<MqlTick> tickData;
int CopyTicks(string,std::vector<MqlTick>&out,int,ulong from,int count){
 tickReads++;assert(count==1);out.clear();for(auto t:tickData)if(t.time_msc>=(long long)from){out.push_back(t);break;}return out.size();
}
'''
code='\n'.join(parts)
code=code.replace('datetime time;};','datetime time;long long time_msc=0;};')
code=code.replace('struct CInducementZone {',support+'\nstruct CInducementZone {')
code=code.replace('string symbol="X",outcome,', 'string setupType;string symbol="X",outcome,')
code=code.replace('MS* msHtf;', 'MS* msHtf;int digits=3;Ind* lbLogicLtf=nullptr;')
code=code.replace('struct EntryContext {','''struct EntryContext {Filter indEntry,opposingLBEntry;
 bool stillValid=true;
 bool GoldSweepStillValid(const SGoldSweepSignal&,datetime){return stillValid;}
''')
code=code.replace('struct CTradeRejection {','''struct CTradeRejection {
 static bool InvalidSL(bool buy,double entry,double sl){return buy?sl>=entry:sl<=entry;}
 static bool Overlap(bool allow,double target,double covered){return !allow||covered<target*.5;}
 static bool LowRR(bool block,bool,double rr,double required){return block&&rr<required;}
''')
code+=r'''
 int activeGate=0;
 int GoldActiveIndGate(bool,double,datetime,bool=false){return activeGate;}
 bool sequenceBlocked=false;
 bool GoldSweepSequenceBlocked(const SGoldSweepSignal&,datetime){return sequenceBlocked;}
 bool m_simFailed=false,m_allowOverlappingTrades=false,m_adjustTPForSpread=false,m_blockLessRR=false;
 int m_tpPriority1=1;double m_slBufferPips=1;ulong m_ticketCounter=1000;datetime m_goldSweepEntrySeen=0;
 bool m_sweepAlternatingPatternWait=false;
 bool m_slsweptActiveIndConfirmation=true,activeInd=false;
 bool pivotIndOverlap=false;double pivotSpreadSeen=-1;
 bool GoldSweepPivotIndBlocked(const SGoldSweepSignal&,datetime,double spread){pivotSpreadSeen=spread;return !m_slsweptActiveIndConfirmation&&pivotIndOverlap;}
 std::vector<SGoldSweepConfirmation> m_goldSweepConfirmations;
 bool GoldSweepNeedsConfirmation(const SGoldSweepSignal&,datetime){return m_slsweptActiveIndConfirmation&&activeInd;}
 Filter m_setupIndEntry,m_setupOpposingLBEntry;double sizedLots=.1;bool replacingSeen=true;
 double CalculateLotSize(bool,double,double,double,double,bool replacing){replacingSeen=replacing;return sizedLots;}
 double FindOpposingLB_TP(bool,double,datetime,datetime,double,double,double,int,Ind*){return mockTarget;}
 double FindOpposingIND_TP(bool,double,datetime,datetime,double,double,double,int,Ind*){return mockTarget;}
'''
for name in ['GoldFirstExecutionTick','GoldSweepEntryOwner','GoldSweepEntryFilters','OpenGoldSweepEntry','DispatchGoldSweepEntry','TryGoldSweepEntry']:
    s=method(name).replace('s_replayOwners','owners')
    for pointer in ['owner','m1LBContext']:
        s=s.replace(pointer+'.',pointer+'->')
    s=s.replace('MqlTick ticks[];','std::vector<MqlTick> ticks;').replace('(long)first','(long long)first').replace('(long)through','(long long)through')
    code+=s
code+=r'''
};
std::vector<SBacktestGlobalTrade> CMarcoBacktestInstance::s_global_trades;
std::vector<CMarcoBacktestInstance*> CMarcoBacktestInstance::owners;
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void eq(double a,double b){CHECK(std::abs(a-b)<1e-8);}
int main(){
 // A blocked exit also arms entry waits. Share across setup scenarios only when
 // the symbol and entry timeframe match; all other entry guards stay local.
 for(bool buy:{false,true})for(bool exitSource:{false,true})for(int scope=0;scope<3;scope++){
  CMarcoBacktestInstance source,h;EntryContext c;Ind ind;MS ms;
  h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;source.m_enableSLSweptEntries=false;
  source.m_tradeTF=3;source.m_tpTF=scope==1?3:1;if(scope==2)source.m_symbol="OTHER";
  h.owners={&source,&h};h.s_global_trades.clear();int d=buy?1:-1;
  SGoldSweepSignal old={120,200,110,buy?90.:110.,d};
  source.m_trades.resize(1);
  if(exitSource)source.RememberGoldSweepRejection(source.m_trades[0].goldSweepRepeat,old,200);
  else source.RememberGoldSweepRejection(source.m_goldSweepEntryRepeat,old,200);
  c.repeatRequired=true;c.repeatPivotTime=250;c.repeatPivotPrice=buy?95:105;
  c.available=300;c.eventTime=280;c.direction=d;c.sweep={260,300,250,c.repeatPivotPrice,d};
  h.TryGoldSweepEntry(300,301,300,100,101);
  CHECK(h.m_goldSweepEntryRepeat.waiting==(scope==0));CHECK(h.m_trades.size()==(scope==0?0:1));
 }
 // Rejection history is causal. A later decision cannot leak backward, and a
 // rejection of sweep #2 on this close cannot hide the earlier rejected sweep.
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;h.owners={&h};int d=buy?1:-1;SGoldSweepRepeat state{};
  SGoldSweepSignal old={120,200,110,100.,d},later={260,300,250,100.,d};
  h.RememberGoldSweepRejection(h.m_goldSweepEntryRepeat,old,200);
  h.SyncGoldSweepRepeatBlocks(state,200);CHECK((buy?state.blockedBuy.time:state.blockedSell.time)==0);
  h.RememberGoldSweepRejection(h.m_goldSweepEntryRepeat,later,400);
  h.SyncGoldSweepRepeatBlocks(state,300);CHECK((buy?state.blockedBuy.time:state.blockedSell.time)==120);
  h.SyncGoldSweepRepeatBlocks(state,400);CHECK((buy?state.blockedBuy.time:state.blockedSell.time)==120);
  h.SyncGoldSweepRepeatBlocks(state,401);CHECK((buy?state.blockedBuy.time:state.blockedSell.time)==260);
  h.SyncGoldSweepRepeatBlocks(state,86400);CHECK((buy?state.blockedBuy.time:state.blockedSell.time)==0);
 }
 // A rejected first sweep makes the second wait beyond its own confirmation.
 for(bool buy:{false,true})for(bool convert:{false,true})for(bool veto:{false,true})for(bool sizing:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.owners={&h};h.s_global_trades.clear();int d=buy?1:-1;
  c.available=200;c.eventTime=180;c.direction=d;c.sweep={120,200,110,buy?90.:110.,d};
  h.sequenceBlocked=!sizing;if(sizing)h.sizedLots=0;
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.empty());
  CHECK((buy?h.m_goldSweepEntryRepeat.blockedBuy.time:h.m_goldSweepEntryRepeat.blockedSell.time)==120);
  h.sequenceBlocked=false;h.sizedLots=.1;c.repeatRequired=true;
  c.available=300;c.eventTime=280;c.sweep={260,300,110,buy?80.:120.,d};
  c.repeatPivotTime=250;c.repeatPivotPrice=buy?95:105;
  h.activeInd=true;h.m_slsweptActiveIndConfirmation=true; // Must not add another wait on release.
  h.TryGoldSweepEntry(300,301,300,100,101);CHECK(h.m_trades.empty());CHECK(h.m_goldSweepEntryRepeat.waiting);
  h.TryGoldSweepEntry(300,302,300,100,101);CHECK(h.m_trades.empty());
  c.available=350;c.eventTime=280;h.TryGoldSweepEntry(350,351,350,100,101);CHECK(h.m_trades.empty());
  c.available=400;c.eventTime=380;c.direction=convert?-d:d;c.replaces=convert;
  if(convert){c.sweep={340,400,330,buy?130.:70.,-d};c.repeatPivotTime=330;c.repeatPivotPrice=buy?108:92;}
  h.sequenceBlocked=veto;
  h.TryGoldSweepEntry(400,401,400,100,101);CHECK(h.m_trades.size()==(veto?0:1));
  CHECK(!h.m_goldSweepEntryRepeat.waiting&&h.m_goldSweepEntryRepeat.released);CHECK(h.m_goldSweepConfirmations.empty());
  if(!veto){auto &t=h.m_trades[0];CHECK(t.direction==(convert?-d:d)&&t.openTime==401);
   eq(t.goldSweepEntryPivot,c.repeatPivotPrice);eq(anchorUsed,c.repeatPivotPrice);}
  auto before=h.m_trades.size();h.TryGoldSweepEntry(400,402,400,100,101);CHECK(h.m_trades.size()==before);
 }
 // A new blockade during the extra wait permanently cancels the old signal.
 for(bool buy:{false,true})for(bool atDiscovery:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.owners={&h};h.s_global_trades.clear();int d=buy?1:-1;
  SGoldSweepSignal old={120,200,110,buy?90.:110.,d};h.RememberGoldSweepRejection(h.m_goldSweepEntryRepeat,old,200);
  c.repeatRequired=true;c.repeatPivotTime=250;c.repeatPivotPrice=buy?95:105;
  c.available=300;c.eventTime=280;c.direction=d;c.sweep={260,300,250,c.repeatPivotPrice,d};
  if(atDiscovery)h.activeGate=-1;
  h.TryGoldSweepEntry(300,301,300,100,101);
  h.activeGate=-1;c.available=350;c.eventTime=0;h.TryGoldSweepEntry(350,351,350,100,101);
  CHECK(!h.m_goldSweepEntryRepeat.waiting&&h.m_trades.empty());
  h.activeGate=0;c.available=400;c.eventTime=380;h.TryGoldSweepEntry(400,401,400,100,101);
  CHECK(h.m_trades.empty());
 }
 // Directional override: every strategy veto may be active; actual stop/risk execution still applies.
 for(bool buy:{false,true})for(int gate:{-1,0,1})for(int failure=0;failure<4;failure++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.activeGate=gate;h.sequenceBlocked=true;h.pivotIndOverlap=true;h.activeInd=true;
  h.m_setupIndEntry.pivotBlock=true;h.m_setupOpposingLBEntry.priceBlock=true;
  h.m_slsweptActiveIndConfirmation=true;h.m_blockLessRR=true;mockTarget=101;
  context.available=200;context.eventTime=140;context.direction=buy?1:-1;
  context.sweep={120,200,110,buy?90.:110.,buy?1:-1};h.owners={&h};h.s_global_trades.clear();
  if(failure==1)h.sizedLots=0; // risk/margin sizing refuses volume
  if(failure==2)brokerReject=1;
  if(failure==3)context.sweep.pivotPrice=buy?120:80; // invalid stop
  h.TryGoldSweepEntry(200,201,200,100,101);
  CHECK(h.m_trades.size()==(gate==1&&failure==0?1:0));CHECK(h.m_goldSweepConfirmations.empty());
  // Removing a blocking zone must never revive the same signal.
  h.activeGate=1;h.sequenceBlocked=false;h.sizedLots=.1;brokerReject=0;context.sweep.pivotPrice=buy?90:110;
  auto before=h.m_trades.size();h.TryGoldSweepEntry(200,202,200,100,101);CHECK(h.m_trades.size()==before);
 }
 mockTarget=0;
 // A pending confirmation is permanently discarded if a blocking active zone appears.
 for(bool buy:{false,true}){
  CMarcoBacktestInstance h;EntryContext c;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&c;
  h.activeInd=true;h.m_slsweptActiveIndConfirmation=true;h.owners={&h};h.s_global_trades.clear();
  c.available=200;c.eventTime=140;c.direction=buy?1:-1;c.sweep={120,200,110,buy?90.:110.,buy?1:-1};
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_goldSweepConfirmations.size()==1);
  h.activeGate=-1;c.available=300;c.eventTime=240;h.TryGoldSweepEntry(300,301,300,100,101);
  CHECK(h.m_goldSweepConfirmations.empty()&&h.m_trades.empty());
  h.activeGate=1;c.available=400;c.eventTime=340;h.TryGoldSweepEntry(400,401,400,100,101);CHECK(h.m_trades.empty());
 }
 // Immediate mode's protected-buffer veto applies even with optional guards off;
 // confirmation mode preserves its two-structure entry and protected stop.
 for(bool confirm:{false,true})for(bool guards:{false,true})for(bool buy:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.m_slsweptActiveIndConfirmation=confirm;h.m_slsweptEntryGuardrails=guards;h.pivotIndOverlap=true;h.activeInd=true;
  int d=buy?1:-1;context.available=200;context.eventTime=140;context.direction=d;context.close=100;
  context.sweep={120,200,110,buy?90.:110.,d};h.owners={&h};h.s_global_trades.clear();
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.empty());
  if(!confirm){eq(h.pivotSpreadSeen,1);h.pivotIndOverlap=false;}
  context.available=300;context.eventTime=240;h.TryGoldSweepEntry(300,301,300,100,101);
  CHECK(h.m_trades.size()==(confirm?1:0)); // A veto never becomes a delayed entry.
  if(confirm){eq(anchorUsed,buy?90:110);eq(h.pivotSpreadSeen,1);}
 }
 for(bool buy:{false,true})for(bool oppositeOpen:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1};h.owners={&h};h.s_global_trades.clear(); // Protected pivot can follow renamed event.
  if(oppositeOpen){Trade old;old.openTime=100;old.direction=buy?-1:1;old.ticket=999;CGoldDeVanciExits::Build(old.tpPlan,!buy,100,buy?110:90);h.m_trades={old};}
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.size()==(oppositeOpen?2:1));
  auto &t=h.m_trades.back();CHECK(t.direction==(buy?1:-1)&&t.isOpen&&t.openTime==201&&t.goldEntryBar==200);
  eq(t.openPrice,buy?101:100);eq(anchorUsed,buy?90:110);eq(t.goldSweepEntryPivot,buy?90:110);eq(t.slPrice,buy?88:112);
  CHECK(!h.replacingSeen&&t.tpPlan.count==0);CHECK(t.goldIndTargetCount==0);
  CHECK(t.goldSweepOpenedFlat==!oppositeOpen);CHECK(t.goldSweepTime==120);
  if(oppositeOpen){CHECK(h.m_trades[0].isOpen);eq(h.m_trades[0].tpPlan.remaining,1);} // Never touched the old trade.
  auto count=h.m_trades.size();h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.size()==count);
 }
 for(int mode=0;mode<10;mode++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  context.sweep={120,200,110,90.,1};h.owners={&h};h.s_global_trades.clear();
  if(mode==0)context.sweep.pivotTime=0;
  if(mode==1)context.sweep.pivotPrice=120;
  if(mode==2)h.sizedLots=0;
  if(mode==3)brokerReject=1;
  if(mode==4)profitCalculation=false;
  if(mode==5)h.m_setupIndEntry.pivotBlock=true;
  if(mode==6)h.m_setupIndEntry.priceBlock=true;
  if(mode==7)h.m_setupOpposingLBEntry.pivotBlock=true;
  if(mode==8)h.m_setupOpposingLBEntry.priceBlock=true;
  if(mode==9)context.sweep.pivotTime=200; // Pivot must be known before confirmation close.
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.empty());
  // Immediate rejected signals are not retried on a later quote.
  h.sizedLots=.1;brokerReject=0;profitCalculation=true;h.m_setupIndEntry={};h.m_setupOpposingLBEntry={};
  context.sweep.pivotTime=110;context.sweep.pivotPrice=90;
  h.TryGoldSweepEntry(200,210,200,100,101);CHECK(h.m_trades.empty());
 }
 // The selected EntryTF filters remain active with a different setup TF.
 for(int mode=0;mode<4;mode++){
  CMarcoBacktestInstance h;EntryContext context;h.m_tradeTF=3;h.m_tpTF=5;h.m1LBContext=&context;
  if(mode==0)context.indEntry.pivotBlock=true;
  if(mode==1)context.indEntry.priceBlock=true;
  if(mode==2)context.opposingLBEntry.pivotBlock=true;
  if(mode==3)context.opposingLBEntry.priceBlock=true;
  SGoldSweepSignal s={120,200,110,90,1};CHECK(!h.GoldSweepEntryFilters(s,200,100,1));
 }
 CMarcoBacktestInstance a,b;a.m_tradeTF=1;b.m_tradeTF=3;a.m_tpTF=b.m_tpTF=5;a.owners={&a,&b};
 CHECK(a.GoldSweepEntryOwner()&&!b.GoldSweepEntryOwner());a.m_simFailed=true;CHECK(b.GoldSweepEntryOwner());
 a.m_simFailed=false;a.m_symbol="other";CHECK(b.GoldSweepEntryOwner());
 // A new same-side sweep adds regardless of profit, TP reference or overlap input.
 for(bool allow:{false,true})for(bool buy:{false,true})for(double oldEntry:{80.,100.,120.})for(double oldTP:{0.,110.}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1};h.owners={&h};h.s_global_trades.clear();h.m_allowOverlappingTrades=allow;
  Trade old;old.direction=buy?1:-1;old.openPrice=oldEntry;old.tpPrice=oldTP;h.m_trades={old};
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.size()==2);
  CHECK(h.m_trades[0].isOpen);CHECK(h.m_trades.back().direction==old.direction);CHECK(!h.replacingSeen);
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.size()==2); // One add per sweep.
 }

 // Conversion exits are immediate, affect only the source trade, and do not
 // wait for an SL or require the original position to have been opened flat.
 for(bool buy:{false,true})for(bool flat:{false,true})for(bool entries:{false,true})
 for(bool exits:{false,true})for(bool exitGuards:{false,true})for(bool veto:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.owners={&h};h.s_global_trades.clear();context.replaces=true;
  h.m_enableSLSweptEntries=entries;h.m_enableSLSweptExits=exits;h.m_slsweptExitGuardrails=exitGuards;h.sweepIndBlocked=veto;
  Trade old;old.goldSweepTime=120;old.goldSweepEntryTF=1;old.direction=buy?1:-1;old.goldSweepOpenedFlat=flat;
  CGoldDeVanciExits::Build(old.tpPlan,buy,100,buy?90:110);old.tpPlan.remaining=.5;h.m_trades={old};
  context.sweep={220,300,250,buy?110.:90.,buy?-1:1};
  // The source position is losing; invalidation still closes it at executable bid/ask.
  double bid=buy?95:104,ask=bid+1;
  h.ApplyGoldSweepExits(300,301,bid,ask);bool closed=exits&&!(exitGuards&&veto);
  CHECK(h.m_trades[0].isOpen==!closed);
  if(closed){eq(h.m_trades[0].tpPlan.remaining,0);CHECK(h.m_trades[0].closeTime==301);
   eq(h.m_trades[0].closePrice,buy?bid:ask);CHECK(h.m_trades[0].tpPlan.kind[0]==5);CHECK(h.m_losses==1);eq(h.m_currentBalance,490);}
  h.TryGoldSweepEntry(300,301,300,bid,ask);CHECK(h.m_trades.size()==1+(entries&&!veto));
  if(entries&&!veto){CHECK(h.m_trades.back().direction==(buy?-1:1));CHECK(h.m_trades.back().openTime==301);eq(anchorUsed,buy?110:90);}
  auto count=h.m_trades.size();double balance=h.m_currentBalance;
  h.ApplyGoldSweepExits(300,301,bid,ask);h.TryGoldSweepEntry(300,302,300,bid,ask);
  CHECK(h.m_trades.size()==count);eq(h.m_currentBalance,balance);
 }
 // Entry vetoes and risk failures do not undo a source-invalidation exit.
 for(int veto=0;veto<5;veto++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.owners={&h};h.s_global_trades.clear();context.replaces=true;
  Trade old;old.goldSweepTime=120;old.goldSweepEntryTF=1;CGoldDeVanciExits::Build(old.tpPlan,true,100,90);h.m_trades={old};
  context.sweep={220,300,250,110.,-1};
  if(veto==0)h.sequenceBlocked=true;
  if(veto==1)h.m_setupIndEntry.priceBlock=true;
  if(veto==2)h.m_setupOpposingLBEntry.priceBlock=true;
  if(veto==3)h.sizedLots=0;
  if(veto==4){h.m_slsweptActiveIndConfirmation=false;h.pivotIndOverlap=true;}
  h.ApplyGoldSweepExits(300,301,99,100);h.TryGoldSweepEntry(300,301,300,99,100);
  CHECK(!h.m_trades[0].isOpen&&h.m_trades.size()==1);
 }
 // Unrelated, IND-origin, wrong-TF and already closed positions must be untouched.
 for(int mode=0;mode<4;mode++){
  CMarcoBacktestInstance h;EntryContext context;h.m1LBContext=&context;context.replaces=mode!=0;
  Trade old;old.goldSweepTime=mode==1?0:120;old.goldSweepEntryTF=mode==2?5:1;old.isOpen=mode!=3;
  CGoldDeVanciExits::Build(old.tpPlan,true,100,90);h.m_trades={old};context.sweep={220,300,250,110.,-1};
  h.ApplyGoldSweepExits(300,301,99,100);eq(h.m_currentBalance,500);eq(h.m_trades[0].tpPlan.remaining,1);
 }
 // Counter-run veto obeys the entry guard switch and never becomes a delayed entry.
 for(bool guards:{false,true})for(bool buy:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.owners={&h};h.s_global_trades.clear();h.sequenceBlocked=true;h.m_slsweptEntryGuardrails=guards;
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1};h.TryGoldSweepEntry(200,201,200,100,101);
  CHECK(h.m_trades.size()==(guards?0:1));h.sequenceBlocked=false;h.TryGoldSweepEntry(200,202,200,100,101);
  CHECK(h.m_trades.size()==(guards?0:1));
 }
 // Linked opposing IND blocks fresh sweeps and adds without retry/wait.
 for(bool buy:{false,true})for(bool add:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1};h.owners={&h};h.s_global_trades.clear();
  if(add){Trade old;old.direction=buy?1:-1;h.m_trades={old};}
  auto count=h.m_trades.size();h.sweepIndBlocked=true;h.TryGoldSweepEntry(200,201,200,100,101);
  CHECK(h.m_trades.size()==count);h.sweepIndBlocked=false;h.TryGoldSweepEntry(200,202,200,100,101);
  CHECK(h.m_trades.size()==count);
 }
 // Independent entry/exit switches: exit selection never changes entry permission.
 for(bool entries:{false,true})for(bool exits:{false,true})for(bool near:{false,true}){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.m_enableSLSweptEntries=entries;h.m_enableSLSweptExits=exits;h.sweepNearIndBlocked=near;
  context.sweep={120,200,150,90,1,100};h.owners={&h};h.s_global_trades.clear();
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.size()==(entries&&!near?1:0));
  if(near){h.sweepNearIndBlocked=false;h.TryGoldSweepEntry(200,202,200,100,101);CHECK(h.m_trades.empty());}
 }

 // Guardrail toggles are independent. Exercise fresh/add/queued entries with
 // each strategic veto individually, so one veto cannot conceal another.
 for(bool buy:{false,true})for(bool entryGuard:{false,true})for(bool exitGuard:{false,true})
 for(int veto=0;veto<11;veto++)for(int path=0;path<2;path++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.m_slsweptEntryGuardrails=entryGuard;h.m_slsweptExitGuardrails=exitGuard;
  h.m_tradeTF=3;h.m_tpTF=1;h.owners={&h};h.s_global_trades.clear();
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1,100};
  if(veto==0)h.sweepIndBlocked=true;
  if(veto==1)h.sweepNearIndBlocked=true;
  if(veto==2)h.m_setupIndEntry.pivotBlock=true;
  if(veto==3)h.m_setupIndEntry.priceBlock=true;
  if(veto==4)h.m_setupOpposingLBEntry.pivotBlock=true;
  if(veto==5)h.m_setupOpposingLBEntry.priceBlock=true;
  if(veto==6)context.indEntry.pivotBlock=true;
  if(veto==7)context.indEntry.priceBlock=true;
  if(veto==8)context.opposingLBEntry.pivotBlock=true;
  if(veto==9)context.opposingLBEntry.priceBlock=true;
  if(veto==10){h.m_blockLessRR=true;h.m_fallbackRR=4;mockTarget=buy?105:95;h.m_tpPriority1=0;}
  if(path>0){Trade old;old.direction=buy?1:-1;h.m_trades={old};}
  datetime known=200;
  auto count=h.m_trades.size();h.TryGoldSweepEntry(known,known+1,known,100,101);
  CHECK(h.m_trades.size()==count+(entryGuard?0:1));
  if(!entryGuard)CHECK(h.m_setupIndEntry.pivotChecks==0&&context.opposingLBEntry.priceChecks==0);
  h.TryGoldSweepEntry(known,known+2,known,100,101);CHECK(h.m_trades.size()==count+(entryGuard?0:1));
  mockTarget=0;
 }
 // Unguarded entries still require an executable, correctly sized trade.
 for(int failure=0;failure<5;failure++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.m_slsweptEntryGuardrails=false;h.owners={&h};h.s_global_trades.clear();context.sweep={120,200,150,90,1,100};
  if(failure==0)h.sizedLots=0;
  if(failure==1)brokerReject=1;
  if(failure==2)profitCalculation=false;
  if(failure==3)context.sweep.pivotPrice=120;
  if(failure==4)context.sweep.available=300;
  h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.empty());
  brokerReject=0;profitCalculation=true;
 }
 // OFF blocks fresh entries, same-side adds and pending rename-after-SL entries.
 for(bool buy:{false,true})for(int mode=0;mode<3;mode++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.m_enableSLSweptEntries=false;h.owners={&h};h.s_global_trades.clear();context.sweep={120,200,150,buy?90.:110.,buy?1:-1};
  if(mode>0){Trade old;old.direction=buy?1:-1;
   if(mode==2){old.isOpen=false;old.goldStopped=true;old.closeTime=190;old.goldSweepReplacement=context.sweep;}
   h.m_trades={old};}
  auto count=h.m_trades.size();h.TryGoldSweepEntry(200,201,200,100,101);CHECK(h.m_trades.size()==count);
  h.OpenGoldSweepEntry(context.sweep,200,201,200,100,101);CHECK(h.m_trades.size()==count);
  CHECK(h.m_goldSweepEntrySeen==0);
 }

 // Active IND sequence: mirrored, distinct EntryTF events, original sweep SL,
 // guards at detection and execution, cancellation and optional old behavior.
 for(bool buy:{false,true})for(int mode=0;mode<10;mode++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.owners={&h};h.s_global_trades.clear();h.activeInd=true;
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1};
  context.available=200;context.eventTime=190;context.direction=buy?1:-1;
  if(mode==0)h.m_slsweptActiveIndConfirmation=false;
  if(mode==1)h.activeInd=false;
  if(mode==2)h.sweepIndBlocked=true;
  if(mode==8)h.sweepNearIndBlocked=true;
  if(mode==9){Trade old;old.direction=buy?1:-1;old.openPrice=buy?120:80;h.m_trades={old};}
  int initial=h.m_trades.size();
  h.TryGoldSweepEntry(200,201,200,100,101);
  if(mode<2){CHECK(h.m_trades.size()==initial+1);continue;}
  CHECK(h.m_trades.size()==initial);
  h.sweepIndBlocked=false;h.sweepNearIndBlocked=false;
  h.TryGoldSweepEntry(200,202,200,100,101);CHECK(h.m_trades.size()==initial);
  if(mode==3){context.available=250;context.eventTime=240;context.direction=buy?-1:1;h.TryGoldSweepEntry(250,251,250,100,101);}
  if(mode==4)context.stillValid=false;
  if(mode==5)h.sweepIndBlocked=true;
  if(mode==6)h.m_setupIndEntry.priceBlock=true;
  context.available=300;context.eventTime=290;context.direction=buy?1:-1;
  h.TryGoldSweepEntry(300,303,300,100,101);
  bool entered=mode==7||mode==9;
  CHECK(h.m_trades.size()==initial+(entered?1:0));
  if(entered){CHECK(h.m_trades.back().openTime==303);eq(anchorUsed,buy?90:110);CHECK(h.m_trades.back().goldSweepTime==120);}
  context.stillValid=true;h.sweepIndBlocked=false;h.m_setupIndEntry.priceBlock=false;
  context.available=400;context.eventTime=390;
  h.TryGoldSweepEntry(400,401,400,100,101);CHECK(h.m_trades.size()==initial+(entered?1:0));
 }


 // Qualified prior run uses the first confirming structure, including active
 // IND entries, while all vetoes and execution checks still apply.
 for(bool buy:{false,true})for(bool fast:{false,true})for(int veto=0;veto<8;veto++){
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.owners={&h};h.s_global_trades.clear();h.activeInd=true;
  context.sweep={120,200,150,buy?90.:110.,buy?1:-1};context.sweep.singleStructure=fast;
  context.available=200;context.eventTime=190;context.direction=buy?1:-1;
  if(veto==1)h.sequenceBlocked=true;
  if(veto==2)h.sweepIndBlocked=true;
  if(veto==3)h.sweepNearIndBlocked=true;
  if(veto==4)h.m_setupIndEntry.priceBlock=true;
  if(veto==5)h.sizedLots=0;
  if(veto==6)brokerReject=1;
  if(veto==7)context.direction=-context.direction;
  h.TryGoldSweepEntry(200,201,200,100,101);
  CHECK(h.m_trades.size()==(fast&&veto==0?1:0));
  if(fast&&veto==0){CHECK(h.m_trades.back().openTime==201);eq(anchorUsed,buy?90:110);}
  h.TryGoldSweepEntry(200,202,200,100,101);CHECK(h.m_trades.size()==(fast&&veto==0?1:0));
  context.available=300;context.eventTime=290;context.direction=buy?1:-1;
  h.TryGoldSweepEntry(300,301,300,100,101);CHECK(h.m_trades.size()==(veto==0?1:0));
  brokerReject=0;
 }
 // Source conversion closes immediately while the optional active-IND entry
 // confirmation still requires two structures before the replacement enters.
 {
  CMarcoBacktestInstance h;EntryContext context;Ind ind;MS ms;h.m_sim={&ind,&ind,&ms};h.m1LBContext=&context;
  h.owners={&h};h.s_global_trades.clear();h.activeInd=true;context.replaces=true;
  Trade old;old.goldSweepTime=100;old.goldSweepEntryTF=1;CGoldDeVanciExits::Build(old.tpPlan,true,100,90);h.m_trades={old};
  context.sweep={120,200,150,110,-1};context.available=200;context.eventTime=190;context.direction=-1;
  h.ApplyGoldSweepExits(200,201,100,101);h.TryGoldSweepEntry(200,201,200,100,101);
  CHECK(!h.m_trades[0].isOpen&&h.m_trades.size()==1);
  context.available=300;context.eventTime=290;h.TryGoldSweepEntry(300,301,300,100,101);
  CHECK(h.m_trades.size()==2);CHECK(h.m_trades[1].openTime==301);eq(anchorUsed,110);
 }
 // Inclusive boundary, first tick only, no later quote or OHLC substitution.
 CMarcoBacktestInstance h;h.m_symbol="ticks";datetime at=0;double quoteBid=0,quoteAsk=0;
 tickData={{99,100,299,299999},{101,102,300,300108},{150,151,301,301000}};
 CHECK(h.GoldFirstExecutionTick(300,360,at,quoteBid,quoteAsk));CHECK(at==300);eq(quoteBid,101);eq(quoteAsk,102);
 int reads=tickReads;CHECK(h.GoldFirstExecutionTick(300,360,at,quoteBid,quoteAsk));CHECK(tickReads==reads);
 tickData={{103,105,400,400000}};CHECK(h.GoldFirstExecutionTick(400,460,at,quoteBid,quoteAsk));eq(quoteAsk,105);
 tickData={{104,106,503,503012}};CHECK(h.GoldFirstExecutionTick(500,560,at,quoteBid,quoteAsk));CHECK(at==503);
 tickData={{104,106,660,660000}};CHECK(!h.GoldFirstExecutionTick(600,660,at,quoteBid,quoteAsk));
 tickData={};CHECK(!h.GoldFirstExecutionTick(700,760,at,quoteBid,quoteAsk));
 tickData={{0,100,800,800000},{99,100,801,801000}};CHECK(!h.GoldFirstExecutionTick(800,860,at,quoteBid,quoteAsk));
 std::cout<<checks<<" Gold sweep entry / first-tick checks passed\n";
}
'''
assert 'CalculateLotSize(buy,entry,sl,bid,ask,false)' in engine
assert engine.index('ApplyGoldSweepExits(signalClose')<engine.index('ApplyGoldStructureFallback(signalClose')
assert 'ReverseGoldTrades(' not in method('TryGoldSweepEntry')
with tempfile.TemporaryDirectory(prefix='gold_sweep_entry_') as folder:
    cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
    cpp.write_text(code)
    subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
