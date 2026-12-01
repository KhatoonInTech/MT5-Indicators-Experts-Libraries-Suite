"""Compare baseline/current production market contexts on identical recorded bars.

Usage: python run_latency_replay_benchmark.py --baseline <saved MQL5 source tree>
Emits every-bar state traces and calculation timings into a temporary directory.
This is not an end-to-end broker-fill or complete EA scheduling benchmark.
"""
from pathlib import Path
import argparse
import hashlib
import json
import subprocess
import sys
import tempfile

parser=argparse.ArgumentParser()
parser.add_argument('--baseline',type=Path,required=True)
args=parser.parse_args()
ROOT=Path(__file__).resolve().parents[2]
OUT=Path(tempfile.mkdtemp(prefix='marco_replay_equivalence_'))
main=r'''
#include <chrono>
int main(int argc,char**argv){
 CMarcoIndEntryFilter::Configure(IND_ENTRY_PRICE);
 Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
 ZigZag* zz=newInstance(settings);CMarcoM1LBContext ctx;
 ctx.Init(true,true,2,1,true,true,10,false,true,true,true,false,false,.1);
 std::ifstream f(argv[1]);string line;std::getline(f,line);int i=0;
 double milliseconds=0;std::cout<<std::setprecision(17);
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream s(line);
  datetime t;double o,h,l,c;long volume,real;int spread;
  if(!(s>>t>>o>>h>>l>>c>>volume>>spread>>real))continue;
  auto start=std::chrono::steady_clock::now();
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,1.0);
  milliseconds+=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
  std::cout<<"BAR "<<t<<" "<<o<<" "<<h<<" "<<l<<" "<<c<<"\n";
  for(int j=0;j<zz->pivots->Total();j++){
   auto p=(Pivot*)zz->pivots->At(j);
   if(p&&p->end)std::cout<<"P "<<p->isHigh<<" "<<p->end->time<<" "<<p->end->price<<"\n";
  }
  for(int j=0;j<ctx.ind->m_zones.Total();j++){
   auto z=(CInducementZone*)ctx.ind->m_zones.At(j);
   std::cout<<"I "<<z->id<<" "<<z->zoneLow<<" "<<z->zoneHigh<<" "<<z->touchCount<<" "
    <<z->isInducement<<" "<<z->qualifiedTime<<" "<<z->isMitigated<<" "<<z->mitigationTime<<"\n";
  }
  for(int j=0;j<ctx.lbs->m_liquidity_blocks.Total();j++){
   auto z=(CLiquidityBlock*)ctx.lbs->m_liquidity_blocks.At(j);
   std::cout<<"L "<<z->id<<" "<<z->zoneLow<<" "<<z->zoneHigh<<" "<<z->createdTime<<" "
    <<z->causalChochTime<<" "<<z->guardQualifiedTime<<" "<<z->isMitigated<<" "<<z->mitigationTime<<"\n";
  }
  SRejectionEvent e;if(ctx.rejectionHistory.Latest(t+60,e))
   std::cout<<"E "<<e.name<<" "<<e.time<<" "<<e.linePrice<<" "<<e.originTime<<" "<<e.originPrice<<"\n";
 }
 std::cerr<<i<<" "<<milliseconds<<"\n";delete zz;
}
'''
results=[]
for engine in ['backtest','live']:
    traces={}
    for label,root in [('baseline',args.baseline),('optimized',ROOT)]:
        adapter=root/'Tests/Marcotrades/replay_us30_context.py'
        env={'__file__':str(adapter)}
        argv=sys.argv
        sys.argv=['replay']+(['--live-context'] if engine=='live' else [])
        try:
            exec(compile(adapter.read_text().split("main = r'''")[0],str(adapter),'exec'),env)
        finally:
            sys.argv=argv
        cpp=OUT/f'{engine}_{label}.cpp';exe=cpp.with_suffix('.exe')
        cpp.write_text(env['mock']+env['source']+main,encoding='utf-8')
        subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
        for fixture in ['us30_20261112_m1.csv','us30_20261117_guard_m1.csv']:
            trace=OUT/f'{engine}_{label}_{fixture}.trace'
            with trace.open('w',encoding='utf-8') as output:
                p=subprocess.run([str(exe),str(ROOT/'Tests/Marcotrades/_review'/fixture)],stdout=output,stderr=subprocess.PIPE,text=True,check=True)
            bars,ms=p.stderr.strip().split()
            row=dict(engine=engine,version=label,fixture=fixture,bars=int(bars),calculation_ms=float(ms),sha256=hashlib.sha256(trace.read_bytes()).hexdigest())
            results.append(row);traces[label,fixture]=row
            print(json.dumps(row),flush=True)
    for fixture in ['us30_20261112_m1.csv','us30_20261117_guard_m1.csv']:
        assert traces['baseline',fixture]['sha256']==traces['optimized',fixture]['sha256'],(engine,fixture,'state mismatch')
(OUT/'results.json').write_text(json.dumps(results,indent=2))
print('Every-bar traces identical. Results:',OUT)
