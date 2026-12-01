"""Exercise production simulator giveback integration without MT5 or trading."""
from pathlib import Path
import re, shutil, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
parts=[(root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text()]
parts.append(r"""
enum {PERIOD_M1=1,TIME_DATE=1,TIME_SECONDS=2};
struct MqlRates {datetime time;double open,high,low,close;};
template<class T> int ArraySize(const std::vector<T>& x){return (int)x.size();}
int iBarShift(string,int,datetime){return 0;}
string TimeToString(datetime x,int){return std::to_string(x);}
string EnumToString(int x){return std::to_string(x);}
template<class...T> string StringFormat(const char*,T...){return "";}
template<class...T> void Print(T...){}
class CMarcoTPVicinity {public:static bool Distance(double,double,double,double&){return false;}};
""")
s=(root/'Include/Custom/Marcotrades/staged_tp.mqh').read_text(encoding='utf-8-sig')
parts.append(s)
backtest=(root/'Include/Custom/Marcotrades/marco_backtest.mqh').read_text(encoding='utf-8-sig')
resolve=backtest[backtest.index('   void              ResolveClosedBar('):backtest.index('   double ExtensionSourcePivot(')]
apply=backtest[backtest.index('   void ApplyProfitGiveback('):backtest.index('   void ObserveEntryClusters(')]
parts.append(r"""
struct Trade {bool isOpen=true,edgeIntrabar=false;datetime openTime=600,closeTime=0;double lots=4,riskAmount=40,realizedProfit=0,edgeBid=0,edgeHigh=0,edgeLow=0,slPrice=0,closePrice=0;ulong ticket=1;string outcome;SMarcoTPPlan tpPlan;};
class Engine {public:
 std::vector<Trade> m_trades;string m_symbol="TEST";int m_tpVicinityTF=1,m_tradeTF=2,executionTF=1,m_wins=0,m_losses=0;
 bool m_enableVicinityExit=false;double m_tpVicinityPips=0,m_fallbackRR=3,m_currentBalance=500;
 struct {int rejectionCount=0;std::vector<MqlRates> rejectionRates;} m_sim;
 int entryFrame=1;int EntryFrame(){return entryFrame;}
 int ExecutionTF(){return executionTF;}
"""+resolve+apply+'};')
parts.append(r"""
int checks=0;void eq(double a,double b){++checks;if(std::abs(a-b)>1e-7){std::cerr<<"check "<<checks<<" expected "<<b<<" got "<<a<<"\n";std::exit(1);}}
// Persisted legacy fallback plan remains eligible before its first profitable partial.
Engine engine(bool buy){Engine e;Trade t;CMarcoStagedTP::Build(t.tpPlan,buy,100,buy?90:110,0,0,1,0,0,.01,2);CMarcoStagedTP::RebaseFill(t.tpPlan,100,3,0,.01,2);e.m_trades.push_back(t);return e;}
int main(){
 for(bool buy:{false,true}) {
  int d=buy?1:-1;auto e=engine(buy);
  auto quote=[&](double r){return 100+d*r*10;};
  auto candle=[&](datetime time,double o,double h,double l,double c){e.ResolveClosedBar(time,quote(o),std::max(quote(h),quote(l)),std::min(quote(h),quote(l)),quote(c),0,.1);};
  candle(600,0,2.2,0,1.2);
  eq(e.m_trades[0].tpPlan.giveback.pending,true);eq(e.m_trades[0].tpPlan.remaining,1);
  e.ApplyProfitGiveback(659,quote(1.2),quote(1.2));eq(e.m_trades[0].tpPlan.remaining,1);
  e.ApplyProfitGiveback(660,quote(1.1),quote(1.1));eq(e.m_trades[0].tpPlan.remaining,.5);
  eq(e.m_trades[0].tpPlan.giveback.price,quote(1.1));eq(e.m_trades[0].tpPlan.giveback.time,660);
  eq(e.m_trades[0].tpPlan.realizedR,.55);eq(e.m_currentBalance,522);
  eq(e.m_trades[0].tpPlan.breakeven,false);eq(e.m_trades[0].tpPlan.structureClosed[0],0);
  e.ApplyProfitGiveback(720,quote(.1),quote(.1));eq(e.m_trades[0].tpPlan.remaining,.5);

  // Both simulator engines must veto an unprofitable/BE close and a next-open gap.
  for(double r:{-.2,0.}){
   e=engine(buy);candle(600,0,2.2,r,r);
   eq(e.m_trades[0].tpPlan.giveback.pending,false);
   e.ApplyProfitGiveback(660,quote(1.1),quote(1.1));eq(e.m_trades[0].tpPlan.remaining,1);
   e=engine(buy);candle(600,0,2.2,0,1.2);
   e.ApplyProfitGiveback(660,quote(r),quote(r));eq(e.m_trades[0].tpPlan.remaining,1);
   eq(e.m_trades[0].tpPlan.giveback.pending,false);eq(e.m_trades[0].tpPlan.giveback.done,false);
   eq(e.m_trades[0].tpPlan.giveback.armed,true);
   e.ApplyProfitGiveback(661,quote(1.1),quote(1.1));eq(e.m_trades[0].tpPlan.remaining,1);
   candle(660,1.1,1.2,1.0,1.1);e.ApplyProfitGiveback(720,quote(1.0),quote(1.0));
   eq(e.m_trades[0].tpPlan.remaining,.5);
  }
  e=engine(buy);candle(600,0,2.2,0,1.2);
  e.ApplyProfitGiveback(660,99,101);eq(e.m_trades[0].tpPlan.remaining,1);
  eq(e.m_trades[0].tpPlan.giveback.pending,false);

  // An intrabar drop recovers by close: no exit. Exact half-RR never arms.
  e=engine(buy);candle(600,0,1.5,0,.1);eq(e.m_trades[0].tpPlan.giveback.armed,false);
  candle(660,.1,2.2,.1,1.8);eq(e.m_trades[0].tpPlan.giveback.pending,false);
  // Existing profitable exit cancels a pending giveback before execution.
  candle(720,1.8,2.2,1.1,1.2);eq(e.m_trades[0].tpPlan.giveback.pending,true);
  CMarcoStagedTP::StructureExit(e.m_trades[0].tpPlan,false,.25,quote(.5),780,4,.01,.01,false);
  e.ApplyProfitGiveback(780,quote(.5),quote(.5));eq(e.m_trades[0].tpPlan.remaining,.75);
  eq(e.m_trades[0].tpPlan.giveback.closed,0);

  // A losing partial remains eligible and halves only the remaining 3 lots.
  e=engine(buy);CMarcoStagedTP::StructureExit(e.m_trades[0].tpPlan,false,.25,quote(-.2),600,4,.01,.01,false);
  candle(660,0,2.2,0,1.2);e.ApplyProfitGiveback(720,quote(1),quote(1));
  eq(e.m_trades[0].tpPlan.remaining,.375);eq(e.m_trades[0].tpPlan.giveback.closed,.375);

  // SELL uses Ask for both peak and confirmation, not chart Bid.
  if(!buy){e=engine(false);e.ResolveClosedBar(600,100,100,78,88,1,.1);
   eq(e.m_trades[0].tpPlan.giveback.peakR,2.1);eq(e.m_trades[0].tpPlan.giveback.pending,true);
   e.ApplyProfitGiveback(660,89,90);eq(e.m_trades[0].tpPlan.giveback.price,90);}

  // Coarser replay clocks still confirm/execute on M1, not at parent bar end.
  e=engine(buy);e.executionTF=5;
  e.m_sim.rejectionRates={{600,quote(0),std::max(quote(2.2),quote(0)),std::min(quote(2.2),quote(0)),quote(1.2)},
                         {660,quote(1.1),std::max(quote(1.4),quote(.9)),std::min(quote(1.4),quote(.9)),quote(1.3)}};
  e.m_sim.rejectionCount=2;
  // Mock PeriodSeconds is replaced below to respect the execution TF.
  e.ResolveClosedBar(600,quote(0),std::max(quote(2.2),quote(0)),std::min(quote(2.2),quote(0)),quote(1.3),0,.1);
  eq(e.m_trades[0].tpPlan.giveback.time,660);eq(e.m_trades[0].tpPlan.giveback.price,quote(1.1));
  eq(e.m_trades[0].tpPlan.remaining,.5);
 }
 std::cout<<"PASS: "<<checks<<" production simulator giveback checks\n";
}
""")
source='\n'.join(parts).replace('int PeriodSeconds(int){return 60;}','int PeriodSeconds(int tf){return tf*60;}')
with tempfile.TemporaryDirectory(prefix='marco_giveback_') as temp:
 cpp=Path(temp)/'test.cpp';exe=Path(temp)/'test.exe';cpp.write_text(source,encoding='utf-8')
 subprocess.run([shutil.which('g++') or r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)

# Gold owns an engine copy; assert it executes exactly the same giveback adapter.
gold=(root/'Include/Custom/Marcotrades/gold_deVanci_backtest.mqh').read_text(encoding='utf-8-sig')
assert gold[gold.index('   void ApplyProfitGiveback('):gold.index('   void ObserveEntryClusters(')]==apply
print('Gold and Marco simulator giveback adapters match exactly')
