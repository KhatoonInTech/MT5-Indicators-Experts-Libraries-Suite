"""Replay exported UKOILc M3 candles to regress the 2026-11-25 phantom LB.

Usage: python replay_ukoil_lb_registration.py <MT5 rates CSV>
Reads exported candles; does not connect to a terminal or place orders.
"""
from pathlib import Path
import subprocess,sys
ROOT=Path(__file__).resolve().parents[2]
adapter=ROOT/'Tests/Marcotrades/run_momentum_context_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("cases=r'''",1)[0],str(adapter),'exec'),env)
support=r'''
const int SERIES_SYNCHRONIZED=999;
struct MqlRates {datetime time;double open,high,low,close;long tick_volume;};
std::vector<MqlRates> candles;
bool SeriesInfoInteger(string,int,int){return true;}
struct Pool {int Rates(string,int,datetime from,datetime through,std::vector<MqlRates>&out){out.clear();for(auto r:candles)if(r.time>=from&&r.time<=through)out.push_back(r);return out.size();}}g_marcoCalculations;
class CMarcoHistoryContext{public:static bool HasPriorContext(datetime bar,datetime session){return bar<session;}};
'''
main=r'''
int main(int argc,char**argv){
 std::ifstream f(argv[1]);string line;std::getline(f,line);
 while(std::getline(f,line)){std::replace(line.begin(),line.end(),',',' ');std::istringstream s(line);MqlRates r;s>>r.time>>r.open>>r.high>>r.low>>r.close>>r.tick_volume;candles.push_back(r);}
 assert(!candles.empty());
 for(bool same:{false,true}){
 CLiquidityBlockLogic::ConfigureRegistration(same);
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 CMarcoMomentumContext ctx;ctx.Init("UKOILc",3,candles[0].time,1795564800LL,.01,.001,1,"Absolute",true,true,2,1,true,true,5,false,true,true,true,false,false);
 bool legitimateInd=false,legitimateLB=false,lateRejected=false;datetime registered=0;
 for(auto r:candles){if(r.time>1795614300LL)break;assert(ctx.Advance(r.time+180));
 for(int j=0;j<ctx.ind->m_zones.Total();j++){
 auto z=(CInducementZone*)ctx.ind->m_zones.At(j);
 if(z->createdTime==1795598100LL&&z->isBullish&&z->isInducement&&z->isMitigated){assert(z->qualifiedTime<=z->mitigationTime);legitimateInd=true;}
 if(z->createdTime==1795609440LL&&z->isBullish&&r.time>=1795611780LL){assert(!z->isInducement);lateRejected=true;}
 }
 for(int i=0;i<ctx.lbs->m_candidates.Total();i++){
 auto lb=(CLiquidityBlock*)ctx.lbs->m_candidates.At(i);
 assert(!(lb->isBullish&&lb->createdTime==1795609440LL));
 }
 for(int i=0;i<ctx.lbs->m_liquidity_blocks.Total();i++){
 auto lb=(CLiquidityBlock*)ctx.lbs->m_liquidity_blocks.At(i);
 assert(!(lb->isBullish&&lb->createdTime==1795609440LL));
 if(lb->isBullish&&lb->createdTime==1795603680LL){legitimateLB=true;registered=lb->registeredTime;}
 }
 }
 assert(legitimateInd&&legitimateLB&&lateRejected);
 std::cout<<"PASS mode="<<same<<": 12:24 source never recognised after mitigation; phantom candidate/registered LB absent through 13:45; lower valid LB registered="<<TimeToString(registered)<<"\n";
 }
}
'''
mock=env['mock'].replace('const double _Point=.1','const double _Point=.001').replace('const int _Digits=1','const int _Digits=3')
out=ROOT/'Tests/Marcotrades/_review';out.mkdir(exist_ok=True)
cpp=out/'ukoil_lb_registration.cpp';exe=out/'ukoil_lb_registration.exe'
cpp.write_text(mock+env['env']['source']+support+env['source']+main)
r=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O0','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if r.returncode:print(r.stderr);raise SystemExit(r.returncode)
subprocess.run([str(exe),sys.argv[1]],check=True)
