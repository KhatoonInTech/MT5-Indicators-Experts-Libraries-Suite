"""Gold IND mitigation continuity: production history, qualification and permanent veto."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r'''",1)[0],str(adapter),'exec'),env)
context=env['env']
cases=r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
struct Cached {bool indEntry=true,isBullish=false,sourceActive=true,isMitigated=false;int touchCount=0;
 datetime entryTriggerTime=0,indAvailable=0,mitigationTime=0;double zoneLow=80,zoneHigh=120;string id="target";};
class Candidate {public:int m_tradeTF=1,selected=1;string m_symbol="X";CMarcoM1LBContext* m1LBContext=nullptr;
 std::vector<Cached>m_htf_lbs;int EntryFrame(){return selected;}
'''+env['method']('SkipEntryTFIndFewStructures')+r'''
};
CInducementZone* source(CMarcoM1LBContext &c,bool buy,datetime step,int pool=0){
 auto z=new CInducementZone();z->id="source";z->isBullish=!buy;z->isInducement=true;
 z->structureRejected=false;z->isMitigated=false;z->qualifiedTime=step;z->zoneLow=90;z->zoneHigh=110;
 if(pool==0)c.goldGuardInd.m_zones.Add(z);else c.ind->m_zones.Add(z);
 c.CaptureGoldSweepIndZones(step);z->isMitigated=true;z->mitigationTime=2*step;
 c.CaptureGoldChainIndMitigations(3*step);c.CaptureGoldSweepIndZones(3*step);return z;
}
int main(){
 for(bool buy:{false,true})for(int n=0;n<=4;n++)for(bool closeMode:{false,true}){
 CMarcoM1LBContext c(1);source(c,buy,60);CGoldIndMitigation::Configure(closeMode?GOLD_IND_MITIGATION_CLOSE:GOLD_IND_MITIGATION_WICK);
 for(int j=0;j<n;j++)c.rejectionHistory.Observe(buy?"BL-BOS":"BR-BOS",180+j*60,240+j*60,60,100);
 c.times={600};c.highs={130};c.lows={70};c.closes={buy?70.:130.};
 string id;datetime st=0;int count=0;
 CHECK(c.GoldIndTooFewStructures(buy,600,660,80,120,660,id,st,count)==(n<3));CHECK(count==std::min(n,3));
 CHECK(!c.GoldIndTooFewStructures(buy,600,660,80,120,659,id,st,count));
 // A structure on the mitigation candle is not between mitigations.
 c.rejectionHistory.Observe(buy?"BL-BOS":"BR-BOS",600,660,60,100);
 CHECK(c.GoldIndTooFewStructures(buy,600,660,80,120,660,id,st,count)==(n<3));
 Candidate candidate;candidate.m1LBContext=&c;Cached state;state.isBullish=buy;state.entryTriggerTime=600;state.indAvailable=660;candidate.m_htf_lbs={state};
 CHECK(candidate.SkipEntryTFIndFewStructures(0,660)==(n<3));CHECK(candidate.m_htf_lbs[0].sourceActive==(n>=3));
 if(closeMode){c.closes[0]=100;CHECK(!c.GoldIndTooFewStructures(buy,600,660,80,120,660,id,st,count));}
 }
 CGoldIndMitigation::Configure(GOLD_IND_MITIGATION_WICK);
 for(bool buy:{false,true}){
 CMarcoM1LBContext c(1);c.times={600};c.highs={130};c.lows={70};c.closes={100};string id;datetime st;int count;
 CHECK(!c.GoldIndTooFewStructures(buy,600,660,80,120,660,id,st,count));
 source(c,buy,60);
 // Opposite structures do not satisfy the required matching count.
 for(int j=0;j<3;j++)c.rejectionHistory.Observe(buy?"BR-BOS":"BL-BOS",180+j*60,240+j*60,60,100);
 CHECK(c.GoldIndTooFewStructures(buy,600,660,80,120,660,id,st,count));CHECK(count==0);
 }
 std::cout<<checks<<" Gold fewer-than-three IND structure checks passed\n";
}

'''
engine=env['engine']
assert engine.index('CaptureGoldChainIndMitigations(available)')<engine.index('CaptureGoldSweepIndZones(available)')
assert engine.index('if(SkipEntryTFIndStructureLink(k,m_sim.run_time[i]))')<engine.index('if(!ReverseGoldTrades(')
with tempfile.TemporaryDirectory(prefix='gold_ind_few_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text(context['mock']+context['source']+cases)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
