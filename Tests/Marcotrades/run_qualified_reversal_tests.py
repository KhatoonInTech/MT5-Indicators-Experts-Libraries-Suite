"""Production replacement policy, durable broker closes and cross-TF replay owners.

Runs against an in-memory fake broker/filesystem. Never connects to a terminal.
"""
from pathlib import Path
import re, subprocess, tempfile

root=Path(__file__).resolve().parents[2]
folder=root/'Include/Custom/Marcotrades'
live=(folder/'marco_live_auto.mqh').read_text(encoding='utf-8-sig')
back=(folder/'marco_backtest.mqh').read_text(encoding='utf-8-sig')

def method(source,name):
 start=re.search(r'^   (?:static )?[A-Za-z_]\w*\s+\*?'+name+r'\(',source,re.M).start()
 a=source.index('{',start);b=a+1;depth=1
 while depth:
  depth+=(source[b]=='{')-(source[b]=='}');b+=1
 return source[start:b]

def adapt(s):
 s=re.sub(r'^#include.*$','',s,flags=re.M)
 s=re.sub(r'\blong\b','long long',s)
 s=re.sub(r'\b(\w+)\s+(\w+)\[\];',r'std::vector<\1> \2;',s)
 s=s.replace('owner.','owner->').replace('GetPointer(this)','this')
 s=re.sub(r'(s_replayOwners\[[^\]]+\])\.',r'\1->',s)
 return s

# Guard ordering: every strategy/cluster/broker gate precedes a destructive close.
process=method(live,'ProcessLive')
close=process.index('CMarcoQualifiedReversal::Close(')
for gate in ('SkipIndPivot(', 'IndEntryReady(', 'SkipIndEntryPrice(', 'IsLegComingFromOppositeLB(',
             'SetupSweepEntryReady(', 'SetupIndEntryReady(', 'BufferedStop(', 'StopTooClose(',
             'CMarcoStagedTP::Build(', 'LowRR(', 'clusterState.book.Blocked(', 'PrepareCheckedEntry('):
 assert process.index(gate)<close,gate
assert process.index('clusterState.book.Consume(')>close
assert process.index('m_nextEntryAttempt = entryAttemptTime + 5;')>close
assert 'ProcessLive(trade,wa,sendWaAlert,clusterStateReady,true);' in process
assert 'if(replacementRecheck || !CandidatePositionsReady(isBull)) continue;' in process
send=method(live,'SendCheckedEntry')
assert send.index('PrepareCheckedEntry(')<send.index('HasOppositePosition(')<send.index('trade.OrderSend(')
transaction=method(live,'OnTradeTransaction')
assert transaction.index('ResumeQualifiedReplacement(sym)')<transaction.index('SaveDailyJournal(')<transaction.index('m_wa.SendMessage(')
assert back.index('uint brokerRejection=')<back.index('if(replacementNeeded)')

mock=(root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text()
history_mock=mock[mock.index('enum {DEAL_ENTRY=200'):mock.index('bool HistoryOrderSelect(')]
mock=mock[:mock.index('double volume=4,sl=90')]
mock+=history_mock
mock=mock.replace('ACCOUNT_LOGIN=10,','ACCOUNT_LOGIN=10,POSITION_TYPE,POSITION_TYPE_BUY,POSITION_TYPE_SELL,POSITION_PRICE_OPEN,')
mock+=r'''
using uint=unsigned int;
enum {PERIOD_CURRENT=0,PERIOD_M1=1,TIME_DATE=1,TIME_SECONDS=2,POINTER_INVALID=0,ACCOUNT_MARGIN_MODE=100,ACCOUNT_MARGIN_MODE_RETAIL_HEDGING=101};
int marginMode=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
template<class T>int ArraySize(const std::vector<T>&v){return v.size();}
template<class T>void ArrayResize(std::vector<T>&v,int n){v.resize(n);}
template<class T>int CheckPointer(T*p){return p?1:0;}
template<class...T>void Print(T...){}
template<class...T>void PrintFormat(T...){}
string EnumToString(int x){return std::to_string(x);}
string TimeToString(datetime x,int){return std::to_string(x);}
struct Position{ulong ticket,id;string symbol;long long magic;int direction;double entry,volume;};
std::vector<Position> positions;int selected=-1;
double bid=98,ask=98.1,step=.01;
datetime clockNow=1000;int sends=0,mode=0;bool checkOK=true;bool turnProfitableOnCheck=false;
ulong waiting=0;MqlTradeRequest pending{};
int PositionsTotal(){return positions.size();}
ulong PositionGetTicket(int i){if(i<0||i>=PositionsTotal())return 0;selected=i;return positions[i].ticket;}
long long PositionGetInteger(int p){auto &v=positions.at(selected);return p==POSITION_IDENTIFIER?v.id:p==POSITION_TYPE?(v.direction==1?POSITION_TYPE_BUY:POSITION_TYPE_SELL):v.magic;}
double PositionGetDouble(int p){auto &v=positions.at(selected);return p==POSITION_PRICE_OPEN?v.entry:p==POSITION_VOLUME?v.volume:p==POSITION_TP?100+v.direction*30:100-v.direction*10;}
string PositionGetString(int){return positions.at(selected).symbol;}
double SymbolInfoDouble(string,int){return step;}
int SymbolInfoInteger(string,int){return 2;}
bool SymbolInfoTick(string,MqlTick&t){t.bid=bid;t.ask=ask;return true;}
long long AccountInfoInteger(int p){return p==ACCOUNT_LOGIN?42:p==ACCOUNT_MARGIN_MODE?marginMode:1;}
bool TerminalInfoInteger(int){return true;}bool MQLInfoInteger(int){return true;}
datetime TimeCurrent(){return clockNow;}
bool HistoryOrderSelect(ulong){return false;}
int HistoryOrderGetInteger(ulong,int){return ORDER_STATE_REJECTED;}
datetime iTime(string,int,int){return 900;}int PeriodSeconds(int){return 60;}
double iOpen(string,int,int){return 100;}double iClose(string,int,int){return 100;}
bool OrderCheck(const MqlTradeRequest&r,MqlTradeCheckResult&c){
 if(turnProfitableOnCheck){bid=102;ask=102.1;}
 c.retcode=checkOK?TRADE_RETCODE_DONE:TRADE_RETCODE_REJECT;return checkOK;
}
struct CTrade{
 void SetAsyncMode(bool){}
 bool PositionModify(ulong,double,double){return true;}
 bool PositionClose(ulong){return false;}
 int ResultRetcode(){return TRADE_RETCODE_REJECT;}double ResultPrice(){return 0;}
 bool OrderSend(const MqlTradeRequest&r,MqlTradeResult&out){
  ++sends;out.order=8000+sends;out.price=r.price;pending=r;
  int i=-1;for(int n=0;n<PositionsTotal();n++)if(positions[n].ticket==r.position)i=n;
  assert(i>=0);assert(r.magic==positions[i].magic);assert(r.volume<=positions[i].volume);
  if(mode==1){out.retcode=TRADE_RETCODE_REJECT;return false;}
  if(mode==2){waiting=r.position;out.retcode=TRADE_RETCODE_TIMEOUT;return false;}
  if(mode==3){out.volume=r.volume/2;positions[i].volume-=out.volume;out.retcode=TRADE_RETCODE_DONE_PARTIAL;return true;}
  out.volume=r.volume;out.retcode=TRADE_RETCODE_DONE;positions.erase(positions.begin()+i);return true;
 }
};
'''
parts=[mock]
for name in ['trade_rejection.mqh','staged_tp.mqh','staged_tp_live.mqh','qualified_reversal.mqh']:
 parts.append(adapt((folder/name).read_text(encoding='utf-8-sig')))
parts.append(r'''class CPositionInfo { public:
 bool SelectByIndex(int i){return PositionGetTicket(i)!=0;}
 string Symbol(){return PositionGetString(POSITION_SYMBOL);}
 int PositionType(){return PositionGetInteger(POSITION_TYPE);}
 long long Magic(){return PositionGetInteger(POSITION_MAGIC);}
 double TakeProfit(){return PositionGetDouble(POSITION_TP);}
 double PriceOpen(){return PositionGetDouble(POSITION_PRICE_OPEN);}
 double PriceCurrent(){return PositionType()==POSITION_TYPE_BUY?bid:ask;}
};
class LiveCandidate {public:
 string m_symbol="TEST";long long m_magic=77;bool m_allowOverlappingTrades=true;
'''+adapt(method(live,'CandidatePositionsReady'))+'\n};')
for name in ['SSimulatedTrade','SBacktestGlobalTrade']:
 parts.append(re.search(r'struct '+name+r'\s*\{.*?\n  };',back,re.S).group())
parts.append('''class CMarcoBacktestInstance {public:
 static std::vector<SBacktestGlobalTrade> s_global_trades;
 static std::vector<CMarcoBacktestInstance*> s_replayOwners;
 string m_symbol="TEST";int m_tradeTF=1;double m_currentBalance=10000;int m_wins=0,m_losses=0;
 bool m_simComplete=false;double m_totalLots=0,m_totalRewards=0;
 std::vector<SSimulatedTrade> m_trades;
''')
for name in ['RegisterReplayOwner','ReplacementOwner','ReplacementTrade','CloseReplacementTrade','ReplaceLosingTrades','SyncGlobalTrades']:
 parts.append(adapt(method(back,name)))
parts.append('''};
std::vector<SBacktestGlobalTrade> CMarcoBacktestInstance::s_global_trades;
std::vector<CMarcoBacktestInstance*> CMarcoBacktestInstance::s_replayOwners;
''')
parts.append(r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed line "<<__LINE__<<": "<<#x<<"\n";abort();}}while(0)
void eq(double a,double b){CHECK(std::abs(a-b)<1e-8);}
SMarcoTPPlan plan(int direction){SMarcoTPPlan p;CHECK(CMarcoStagedTP::Build(p,direction==1,100,100-direction*10,100+direction*20,100+direction*30,1,2,0,.01,2));return p;}
void reset(){positions.clear();files.clear();handles.clear();sends=mode=0;clockNow=1000;checkOK=true;turnProfitableOnCheck=false;bid=98;ask=98.1;}
void position(int d,ulong id=1,long long magic=77,double remaining=1){
 positions.push_back({id+100,id,"TEST",magic,d,100,4*remaining});
 SMarcoLiveTPState s{};s.plan=plan(d);s.plan.remaining=remaining;s.lots=4;s.riskCash=40;s.pendingStage=-1;
 CHECK(CMarcoLiveStagedTP::Save(magic,id,s));
}
void replayTrade(CMarcoBacktestInstance &o,int d,ulong id=1,double remaining=1){
 SSimulatedTrade t{};t.tpPlan=plan(d);t.tpPlan.remaining=remaining;t.ticket=id;t.symbol=o.m_symbol;
 t.openTime=100;t.openPrice=100;t.tpPrice=100+d*20;t.direction=d;t.isOpen=true;t.lots=4;t.riskAmount=40;
 o.m_trades.push_back(t);o.SyncGlobalTrades();CMarcoBacktestInstance::RegisterReplayOwner(&o);
}
int main(){
 CTrade trade;bool found=false,pendingClose=false;
 for(bool overlap:{false,true})for(int d:{-1,1}){
  LiveCandidate candidate;candidate.m_allowOverlappingTrades=overlap;
  reset();position(d);bid=ask=100-d*2;
  CHECK(candidate.CandidatePositionsReady(d==-1)); // replacement is independent of overlap input
  bid=ask=100;CHECK(!candidate.CandidatePositionsReady(d==-1));
  for(double progress:{.49,.5,.75}){
   reset();position(d);SMarcoLiveTPState state;CHECK(CMarcoLiveStagedTP::Load(77,1,state));
   double tp=state.plan.price[CMarcoStagedTP::Primary(state.plan)];
   bid=ask=100+progress*(tp-100);
   CHECK(candidate.CandidatePositionsReady(d==1)==(overlap && progress>=.5));
  }
  reset();position(d);bid=ask=100-d*2;marginMode=0;
  CHECK(candidate.CandidatePositionsReady(d==-1));
  CHECK(!candidate.CandidatePositionsReady(d==1));marginMode=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
 }
 for(int d:{-1,1})for(double remainder:{.25,.5,1.}){
  reset();position(d,1,77,remainder);bid=d==1?98:101.9;ask=d==1?98.1:102;
  MqlTick q{bid,ask};CHECK(CMarcoQualifiedReversal::Ready("TEST",77,d==-1,q,found));CHECK(found);
  CHECK(CMarcoQualifiedReversal::Close(trade,"TEST",77,d==-1,pendingClose));CHECK(!pendingClose);eq(sends,1);CHECK(positions.empty());
  SMarcoLiveTPState s;CHECK(CMarcoLiveStagedTP::Load(77,1,s));eq(s.plan.remaining,0);eq(s.plan.realizedR,-.2*remainder);
  CHECK(CMarcoQualifiedReversal::Close(trade,"TEST",77,d==-1,pendingClose));eq(sends,1);
 }
 for(int d:{-1,1})for(double mark:{99.,100.,101.}){
  reset();position(d);bid=ask=mark;MqlTick q{bid,ask};
  CHECK(CMarcoQualifiedReversal::Ready("TEST",77,d==-1,q,found)==(d*(mark-100)<0));
 }
 // All opposite positions must be losing and owned before the first close.
 for(int d:{-1,1})for(int blocker:{0,1,2,3,4}){
  reset();position(d);position(d,2,blocker==0?99:77);bid=ask=d==1?98:102;
  if(blocker==1)positions[1].entry=bid; // breakeven
  if(blocker==2)positions[1].entry=bid-d; // profitable
  if(blocker==3)files.erase(CMarcoLiveStagedTP::Path(77,2)); // unmanaged
  if(blocker==4)positions[1].volume+=.01; // unexplained/manual addition
  CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,d==-1,pendingClose));eq(sends,0);eq(PositionsTotal(),2);
 }
 reset();position(1);position(1,2);CHECK(CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,2);CHECK(positions.empty());
 // A different symbol and same-side position are not liquidation targets.
 reset();position(1);position(-1,2);position(1,3);positions[2].symbol="OTHER";
 CHECK(CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,1);eq(PositionsTotal(),2);
 // Close preflight failure and a loss that turns profitable while checking.
 reset();position(1);checkOK=false;CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,0);
 checkOK=true;turnProfitableOnCheck=true;CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,0);
 // Rejection preserves the position; no opposite entry or immediate repeated request.
 reset();position(1);mode=1;CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));CHECK(!pendingClose);eq(sends,1);
 CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,1);
 // Timeout survives reload, and cannot duplicate a pending close.
 reset();position(1);mode=2;CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));CHECK(pendingClose);
 CHECK(CMarcoQualifiedReversal::Pending("TEST",77));SMarcoLiveTPState s;CHECK(CMarcoLiveStagedTP::Load(77,1,s));eq(s.pendingStage,MARCO_TP_FULL);
 CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,1);
 // Broker completion is observed as an absent position; no extra tick is required by the close helper.
 positions.clear();CHECK(CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,1);
 // Partial completion remains a blocker until the ledger is reconciled and the remainder is closed.
 reset();position(1);mode=3;CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));CHECK(pendingClose);eq(positions[0].volume,2);
 CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,1);
 mode=0;CMarcoLiveStagedTP::Manage(trade,77,1,"TEST",false,0,1);
 CHECK(CMarcoLiveStagedTP::Load(77,1,s));eq(s.plan.remaining,.5);eq(s.pendingStage,-1);
 CHECK(CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,2);CHECK(positions.empty());
 // A pending unrelated partial is never raced.
 reset();position(1);CHECK(CMarcoLiveStagedTP::Load(77,1,s));s.plan.sequence.pending=true;s.plan.sequence.step=1;s.plan.sequence.share=.25;
 CHECK(CMarcoLiveStagedTP::Save(77,1,s));CHECK(!CMarcoQualifiedReversal::Close(trade,"TEST",77,false,pendingClose));eq(sends,0);
 // Cross-TF replacement closes actual owners and books only the remaining loss.
 for(int d:{-1,1})for(double remaining:{.25,.5,1.}){
  CMarcoBacktestInstance::s_global_trades.clear();CMarcoBacktestInstance::s_replayOwners.clear();
  CMarcoBacktestInstance candidate,a,b;a.m_tradeTF=3;b.m_tradeTF=5;
  replayTrade(a,d,1,remaining);replayTrade(b,d,2,remaining);
  double mark=100-d*2;
  CHECK(candidate.ReplaceLosingTrades(d==-1,200,mark,mark));
  CHECK(!a.m_trades[0].isOpen && !b.m_trades[0].isOpen);
  eq(a.m_trades[0].closeTime,200);eq(b.m_trades[0].closePrice,mark);eq(a.m_trades[0].tpPlan.remaining,0);
  eq(a.m_currentBalance,10000-8*remaining);eq(a.m_trades[0].realizedProfit,-8*remaining);eq(a.m_losses,1);
  CHECK(candidate.ReplaceLosingTrades(d==-1,200,mark,mark));eq(a.m_losses,1);
 }
 for(int blocker:{0,1,3}){
  CMarcoBacktestInstance::s_global_trades.clear();CMarcoBacktestInstance::s_replayOwners.clear();
  CMarcoBacktestInstance candidate,a,b;a.m_tradeTF=3;b.m_tradeTF=5;replayTrade(a,1);replayTrade(b,1,2);
  if(blocker==0)b.m_trades[0].openPrice=98; // BE
  if(blocker==1)b.m_trades[0].openPrice=97; // profit
  b.SyncGlobalTrades();
  if(blocker==3)CMarcoBacktestInstance::s_replayOwners.pop_back(); // no authoritative owner
  CHECK(!candidate.ReplaceLosingTrades(false,200,98,98));CHECK(a.m_trades[0].isOpen);CHECK(b.m_trades[0].isOpen);eq(a.m_currentBalance,10000);
 }
 {
  CMarcoBacktestInstance::s_global_trades.clear();CMarcoBacktestInstance::s_replayOwners.clear();
  CMarcoBacktestInstance candidate,old;old.m_tradeTF=3;replayTrade(old,1);
  old.m_simComplete=true;old.m_trades[0].openTime=200;old.SyncGlobalTrades();
  CHECK(candidate.ReplaceLosingTrades(false,200,98,98.1));
  eq(old.m_totalLots,4);eq(old.m_totalRewards,-.2);eq(old.m_currentBalance,9992);
 }
 std::cout<<checks<<" qualified-reversal assertions passed; live broker close + cross-TF replay\n";
}
''')
source='\n'.join(parts)
with tempfile.TemporaryDirectory(prefix='marco_qualified_reversal_') as tmp:
 cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe';cpp.write_text(source,encoding='utf8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
