"""Regression for 1x-spread IND/opposing-LB entry checks; no terminal or orders."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_m1_touch_tests.py'
env={'__file__':str(adapter)}
exec(adapter.read_text().split("cases = r\'\'\'")[0],env)
cases=r'''
};
int checks=0;
void checkAt(bool ok,int line){++checks;if(!ok){std::cerr<<"spread filter failure at "<<line<<"\n";std::exit(1);}}
#define check(x) checkAt((x),__LINE__)
int main(){
 // Production engine methods: both filters/sides/TF sources/modes and ordinary/reversal entries.
 for(bool lb:{false,true})for(bool buy:{false,true})for(int source:{0,1})for(int special:{0,1})for(int mode:{0,1,2,3}){
  Engine e;Context ctx;e.m1LBContext=&ctx;e.filterSpread=1;
  e.m_entryTF=special?ENTRY_TF_LB:ENTRY_TF_M1;e.m_applyEntryPolicyToPreventionExits=special;
  auto &z=e.m_htf_lbs[0];z.isBullish=buy;z.zoneLow=80;z.zoneHigh=120;z.opposingWait.required=special;
  CMarcoIndEntryFilter::Configure((ENUM_MARCO_IND_ENTRY_FILTER)(lb?0:mode));
  CMarcoOpposingLBEntryFilter::Configure((ENUM_MARCO_OPPOSING_LB_ENTRY_FILTER)(lb?mode:0));
  if(lb){auto &f=source?ctx.opposingLBEntry:e.m_setupOpposingLBEntry;f.Begin(90,110);f.Zone("lb",!buy,95,105,120);f.End(120);}
  else{auto &f=source?ctx.indEntry:e.m_setupIndEntry;f.Begin(90,110);f.Zone("ind",buy,95,105,120);f.End(120);}
  if(lb){check(!e.SkipIndPivot(0,240,94,360));check(!e.SkipIndEntryPrice(0,360,106,240,360));}
  z.setupTouchTime=100;
  for(double price:{94.,95.,105.,106.}){
   CMarcoIndEntryFilter::Reset(z.indWait);CMarcoOpposingLBEntryFilter::Reset(z.opposingLBWait);
   check(e.SkipIndPivot(0,240,price,360)==(mode==1||mode==3));
   CMarcoIndEntryFilter::Reset(z.indWait);CMarcoOpposingLBEntryFilter::Reset(z.opposingLBWait);
   check(e.SkipIndEntryPrice(0,360,price,240,360)==(mode==2||mode==3));
   if(mode==2||mode==3){check((lb?z.opposingLBWait.low:z.indWait.low)==94);check((lb?z.opposingLBWait.high:z.indWait.high)==106);}
  }
  check(!e.SkipIndPivot(0,240,93.99,360));check(!e.SkipIndPivot(0,240,106.01,360));
  check(!e.SkipIndEntryPrice(0,360,93.99,240,360));check(!e.SkipIndEntryPrice(0,360,106.01,240,360));
  // Padding is computed per check, without expanding stored zones repeatedly.
  e.filterSpread=0;check(!e.SkipIndPivot(0,240,94,360));check(!e.SkipIndEntryPrice(0,360,106,240,360));
 }
 CMarcoIndEntryFilter::Configure(IND_ENTRY_EITHER);
 CMarcoOpposingLBEntryFilter::Configure(OPPOSING_LB_ENTRY_EITHER);
 for(bool buy:{false,true}){
  CMarcoIndEntryFilter ind;CMarcoOpposingLBEntryFilter lb;SMarcoIndWait iw{};SMarcoOpposingLBWait lw{};string id;
  ind.Begin(80,120);ind.Zone("ind",buy,95,105,120);ind.End(120);
  lb.Begin(80,120);lb.Zone("lb",!buy,95,105,120);lb.End(120);
  check(!ind.SkipPrice(iw,buy,240,300,300,94,id,0));check(!lb.SkipPrice(lw,buy,240,300,300,106,id,-1));
  check(ind.SkipPrice(iw,buy,240,300,300,94,id,1));check(lb.SkipPrice(lw,buy,240,300,300,106,id,1));
  ind.Observe(buy?"BL-CHoCH":"BR-CHoCH",360,420);lb.Observe(buy?"BL-CHoCH":"BR-CHoCH",360,420);
  // Recovery must cross the expanded rejection boundary, still inside the unchanged setup.
  check(!ind.Ready(iw,buy,480,buy?94:106,540,80,120,540));check(!lb.Ready(lw,buy,480,buy?94:106,540,80,120,540));
  check(ind.Ready(iw,buy,480,buy?93.99:106.01,540,80,120,540));check(lb.Ready(lw,buy,480,buy?93.99:106.01,540,80,120,540));
  // Retired/future zones do not become current blockers merely because of padding.
  ind.Begin(80,120);ind.End(600);lb.Begin(80,120);lb.End(600);
  check(!ind.SkipPrice(iw,buy,600,660,660,94,id,1));check(!lb.SkipPrice(lw,buy,600,660,660,106,id,1));
  check(ind.SkipPivot(iw,buy,240,94,660,id,PERIOD_M1,1));check(lb.SkipPivot(lw,buy,240,106,660,id,PERIOD_M1,1));
  check(!ind.SkipPivot(iw,buy,1,94,61,id,PERIOD_M1,1));check(!lb.SkipPivot(lw,buy,1,106,61,id,PERIOD_M1,1));
 }
 // Exact ETHBTC example: Ask above the unpadded bearish LB is now blocked.
 CMarcoOpposingLBEntryFilter f;SMarcoOpposingLBWait w{};string id;
 f.Begin(.028039,.028073);f.Zone("ETHBTC_M3_BR",false,.028039,.028073,120);f.End(120);
 check(!f.SkipPrice(w,true,240,300,300,.028078,id,0));
 check(f.SkipPrice(w,true,240,300,300,.028078,id,.000018));
 check(std::abs(w.low-.028021)<1e-12);check(std::abs(w.high-.028091)<1e-12);
 std::cout<<"PASS: "<<checks<<" spread-padding checks\n";
}
'''
with tempfile.TemporaryDirectory(prefix='marco_entry_spread_') as directory:
    cpp,binary=Path(directory)/'test.cpp',Path(directory)/'test.exe'
    cpp.write_text(env['prefix']+env['methods']+cases)
    compiler=shutil.which('g++') or r'C:\MinGW\bin\g++.exe'
    subprocess.run([compiler,'-std=c++17','-O2',str(cpp),'-o',str(binary)],check=True)
    subprocess.run([str(binary)],check=True)
