"""Read-only offline replay for the Gold IND linkage screenshot."""
from pathlib import Path
import subprocess
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_momentum_context_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("cases=r\'\'\'",1)[0],str(adapter),'exec'),env)
support=r'''
const int SERIES_SYNCHRONIZED=999;
struct MqlRates {datetime time;double open,high,low,close;long tick_volume;};
std::vector<MqlRates> candles;
bool SeriesInfoInteger(string,int,int){return true;}
struct Pool {int Rates(string,int,datetime from,datetime through,std::vector<MqlRates>&out){out.clear();for(auto r:candles)if(r.time>=from&&r.time<=through)out.push_back(r);return out.size();}}g_marcoCalculations;
class CMarcoHistoryContext{public:static bool HasPriorContext(datetime bar,datetime session){return bar<session;}};
'''
policy=(root/'Include/Custom/Marcotrades/gold_deVanci_entry.mqh').read_text(encoding='utf-8-sig')
backtest=(root/'Include/Custom/Marcotrades/gold_deVanci_backtest.mqh').read_text(encoding='utf-8-sig')
guard=backtest.split('   datetime GoldStructureScanStart(',1)[1].split('   bool SkipEntryTFIndLink',1)[0]
guard='datetime GoldStructureScanStart('+guard
for name in ['zz','setup','pv','origin','opposite']:
 guard=guard.replace(name+'.',name+'->')
guard=guard.replace('pivots.','pivots->').replace('start.','start->').replace('end.','end->').replace('m_sim.goldGuardIndHtf.','m_sim.goldGuardIndHtf->').replace('m_sim.indHtf.','m_sim.indHtf->').replace('m_sim.msHtf.','m_sim.msHtf->')
guard='class GoldGuard {public: struct {ZigZag* zzHtf; CInducementLogic* indHtf; CInducementLogic* goldGuardIndHtf; CMarketStructure* msHtf; std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh;} m_sim;'+guard+'};'
main=r'''
int main(int argc,char**argv){
 std::ifstream f(argv[1]);string line;std::getline(f,line);
 while(std::getline(f,line)){std::replace(line.begin(),line.end(),',',' ');std::istringstream s(line);MqlRates r;s>>r.time>>r.open>>r.high>>r.low>>r.close>>r.tick_volume;candles.push_back(r);}
 for(int touches:{2,4}){
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 CMarcoMomentumContext ctx;ctx.Init("XAUUSDc",1,candles[0].time,1795737600LL,.1,.001,1,"Absolute",true,true,touches,1,true,true,5,false,true,true,true,false,false);
 CInducementLogic guardInd;guardInd.Init(2,1,true,true,true,false,false,true,true,5,false);
 for(auto r:candles){
 int priorTrend=ctx.ms->trend;datetime priorProtected=ctx.ms->protected_level_time,priorTarget=ctx.ms->target_level_time,priorBreak=ctx.ms->last_breakout_time;
 assert(ctx.Advance(r.time+60));
 guardInd.Process(ctx.times.size()-1,ctx.times,ctx.opens,ctx.highs,ctx.lows,ctx.closes,ctx.zz,ctx.ms,ctx.ds,ctx.sp,ctx.ob,ctx.fz,ctx.bb,.1);
 bool newStructure=ctx.ms->last_breakout_time==r.time&&ctx.ms->last_breakout_time!=priorBreak;
 datetime lowAnchor=CGoldDeVanciEntry::MitigationAnchor(false,newStructure,priorTrend,priorProtected,priorTarget,ctx.ms->trend,ctx.ms->protected_level_time,ctx.ms->target_level_time);
 datetime highAnchor=CGoldDeVanciEntry::MitigationAnchor(true,newStructure,priorTrend,priorProtected,priorTarget,ctx.ms->trend,ctx.ms->protected_level_time,ctx.ms->target_level_time);
 if(r.time<1795737600LL||r.time>1795743300LL)continue;
 bool event=false;
 for(int j=0;j<ctx.ind->m_zones.Total();j++){
 auto z=(CInducementZone*)ctx.ind->m_zones.At(j);
 if(z->isMitigated&&z->mitigationTime==r.time&&z->isInducement){event=true;
 if(z->id=="Demand / Supply_BEAR_1795737720"){
 GoldGuard g;g.m_sim.zzHtf=ctx.zz;g.m_sim.indHtf=ctx.ind;g.m_sim.goldGuardIndHtf=&guardInd;g.m_sim.msHtf=ctx.ms;g.m_sim.goldAnchorBar={r.time};g.m_sim.goldAnchorLow={g.GoldStructureScanStart(false,lowAnchor,ctx.zz)};g.m_sim.goldAnchorHigh={g.GoldStructureScanStart(true,highAnchor,ctx.zz)};string linked;
 for(int k=0;k<ctx.zz->pivots->Total();k++){
 auto p=(Pivot*)ctx.zz->pivots->At(k);if(p&&p->start&&p->end&&p->end->time>=1795740000LL&&p->end->time<=lowAnchor)
 std::cout<<"ANCHOR APPROACH "<<p->isHigh<<" "<<TimeToString(p->start->time)<<" -> "<<TimeToString(p->end->time)<<" price="<<p->end->price<<"\n";
 }
 bool blocked=g.MitigatingLegFromOpposingInd(z,linked);
 assert(blocked && linked=="Demand / Supply_BULL_1795738260" && g.m_sim.goldAnchorLow[0]==1795740240LL);

 std::cout<<"EXACT GOLD GUARD min="<<touches<<" new_structure="<<newStructure<<" low_anchor="<<TimeToString(lowAnchor)<<" scan_start="<<TimeToString(g.m_sim.goldAnchorLow[0])<<" blocked="<<blocked<<"\n";
 }
 std::cout<<"MIT min="<<touches<<" "<<z->id<<" q="<<TimeToString(z->qualifiedTime)<<" m="<<TimeToString(z->mitigationTime)<<" bounds="<<z->zoneLow<<".."<<z->zoneHigh<<"\n";
 }}
 if(event||r.time==1795766580LL){
 for(int j=std::max(0,ctx.zz->pivots->Total()-5);j<ctx.zz->pivots->Total();j++){
 auto p=(Pivot*)ctx.zz->pivots->At(j);if(p&&p->end&&p->start)std::cout<<" P "<<p->isHigh<<" "<<TimeToString(p->start->time)<<" -> "<<TimeToString(p->end->time)<<" price="<<p->end->price<<" projection="<<(p==ctx.zz->projection)<<"\n";
 }
 for(int j=0;j<ctx.ind->m_zones.Total();j++){
 auto z=(CInducementZone*)ctx.ind->m_zones.At(j);
 if(z->isBullish&&z->zoneLow>3540&&z->zoneHigh<3575)
 std::cout<<" Z "<<z->id<<" recognised="<<z->isInducement<<" reject="<<z->structureRejected<<" touches="<<z->touchCount<<" q="<<TimeToString(z->qualifiedTime)<<" m="<<TimeToString(z->mitigationTime)<<" bounds="<<z->zoneLow<<".."<<z->zoneHigh<<"\n";
 }
 }
 }
 }
}
'''
# Match Gold's setup pipeline: source POIs are not separately mitigated here.
for call in ['ds->UpdateMitigation(closes[i]);','sp->UpdateMitigation(closes[i]);','ob->UpdateMitigation(closes[i]);','fz->UpdateMitigation(closes[i]);','bb->UpdateMitigation(highs[i],lows[i],times[i]);']:
 env['source']=env['source'].replace(call,'')
mock=env['mock'].replace('const double _Point=.1','const double _Point=.001').replace('const int _Digits=1','const int _Digits=3')
out=root/'Tests/Marcotrades/_review';cpp=out/'gold_ind_link_0132.cpp';exe=out/'gold_ind_link_0132.exe'
cpp.write_text(mock+env['env']['source']+support+env['source']+policy+guard+main)
subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
with (out/'gold_ind_link_0132_trace.txt').open('w') as trace:subprocess.run([str(exe),str(out/'gold_ind_link_20261127_m1.csv')],stdout=trace,check=True)
print(out/'gold_ind_link_0132_trace.txt')
