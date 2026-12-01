"""Exercise production opposing-LB filters and live/backtest entry integration.

No terminal connection or orders. Reuses the existing deterministic pivot harness.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
adapter = root / 'Tests/Marcotrades/run_m1_touch_tests.py'
env = {'__file__': str(adapter)}
exec(adapter.read_text().split("cases = r'''")[0], env)
cases = r'''
};
int checks=0;
void checkAt(bool ok,int line){++checks;if(!ok){std::cerr<<"opposing LB failure at "<<line<<"\n";std::exit(1);}}
#define check(x) checkAt((x),__LINE__)
int main(){
 CMarcoIndEntryFilter::Configure(IND_ENTRY_OFF);
 // Both directions, both context sources, all modes, ordinary and special entries.
 for(bool buy:{false,true})for(int source:{0,1})for(int special:{0,1})for(int mode:{0,1,2,3}){
  Engine e;Context ctx;e.m1LBContext=&ctx;
  e.m_entryTF=special?ENTRY_TF_LB:ENTRY_TF_M1;e.m_applyEntryPolicyToPreventionExits=special;
  auto &z=e.m_htf_lbs[0];z.isBullish=buy;z.zoneLow=80;z.zoneHigh=120;z.opposingWait.required=special;
  CMarcoOpposingLBEntryFilter::Configure((ENUM_MARCO_OPPOSING_LB_ENTRY_FILTER)mode);
  auto &f=source?ctx.opposingLBEntry:e.m_setupOpposingLBEntry;
  f.Begin(90,110);f.Zone("opponent",!buy,95,105,120);f.End(120);
  // Nothing may activate before a valid setup touch, even inside an opposing LB.
  check(!e.SkipIndPivot(0,240,100,360));check(!e.SkipIndEntryPrice(0,360,100,240,360));
  check(!z.opposingLBWait.waiting);check(!z.indWait.waiting);
  z.setupTouchTime=100;
  check(e.SkipIndPivot(0,240,100,360)==(mode==1||mode==3));
  CMarcoOpposingLBEntryFilter::Reset(z.opposingLBWait);
  check(e.SkipIndEntryPrice(0,360,100,240,360)==(mode==2||mode==3));
  check(!z.indWait.waiting); // The independent filter must work with IND Off.
  CMarcoOpposingLBEntryFilter::Reset(z.opposingLBWait);
  check(!e.SkipIndPivot(0,240,110,360));check(!e.SkipIndEntryPrice(0,360,110,240,360));
 }
 CMarcoOpposingLBEntryFilter::Configure(OPPOSING_LB_ENTRY_EITHER);
 for(bool buy:{false,true}){
  CMarcoOpposingLBEntryFilter f;SMarcoOpposingLBWait w{};string id;
  f.Begin(90,110);f.Zone("same-side",buy,95,105,120);f.End(120);
  check(!f.SkipPrice(w,buy,240,360,360,100,id));
  f.Begin(90,110);f.Zone("opponent",!buy,95,105,360);f.End(360);
  check(!f.SkipPivot(w,buy,180,100,300,id)); // Future LB cannot reject an earlier pivot.
  check(f.SkipPrice(w,buy,360,420,420,95,id)); // Boundary included.
  CMarcoOpposingLBEntryFilter::Reset(w);
  check(f.SkipPrice(w,buy,360,420,420,105,id));
  // Revised geometry and mitigation preserve the pivot's historical blocker.
  f.Begin(90,110);f.Zone("opponent",!buy,106,110,480);f.End(480);
  CMarcoOpposingLBEntryFilter::Reset(w);
  check(f.SkipPivot(w,buy,360,100,540,id));
  f.Begin(90,110);f.End(600);
  check(!f.SkipPrice(w,buy,600,660,660,100,id));
  check(f.SkipPivot(w,buy,360,100,660,id));
  // Wait persists beyond mitigation. A later directional CHoCH and fresh pivot are mandatory.
  check(!f.Ready(w,buy,780,buy?94:106,840,80,120,840));
  f.Observe(buy?"BL-CHoCH":"BR-CHoCH",660,720);
  check(f.Ready(w,buy,780,buy?94:106,840,80,120,840));
  check(!f.Ready(w,buy,780,buy?95:105,840,80,120,840));
  check(!f.Ready(w,buy,780,buy?80:120,840,80,120,840));
  check(!f.Ready(w,buy,360,buy?94:106,840,80,120,840));
  f.Observe(buy?"BR-CHoCH":"BL-CHoCH",800,840);
  check(!f.Ready(w,buy,780,buy?94:106,840,80,120,840));
  check(CMarcoOpposingLBEntryFilter::Broken(w,buy,buy?79:90,buy?110:121,80,120));
  // Capture raw, qualified-list and IND-vetoed RAW-GUARD sources, but exclude mitigated ones.
  CMarcoOpposingLBEntryFilter captured;CLiquidityBlock normal,guard,mitigated;
  normal.id="raw-or-qualified";normal.isBullish=!buy;normal.zoneLow=90;normal.zoneHigh=95;
  guard.id="raw-guard";guard.isBullish=!buy;guard.zoneLow=100;guard.zoneHigh=105;
  mitigated.id="mitigated";mitigated.isBullish=!buy;mitigated.zoneLow=110;mitigated.zoneHigh=115;mitigated.isMitigated=true;
  CLiquidityBlockLogic lbs;CMarketStructure ms;
  lbs.m_liquidity_blocks.values={&normal,&mitigated};lbs.m_exit_sources.values={&guard};
  captured.Capture(&lbs,&ms,120,80,120);CMarcoOpposingLBEntryFilter::Reset(w);
  check(captured.SkipPrice(w,buy,180,240,240,92,id));check(id==normal.id);
  check(captured.SkipPrice(w,buy,180,240,240,102,id));check(id==guard.id);
  check(!captured.SkipPrice(w,buy,180,240,240,112,id));
  guard.isMitigated=true;captured.Capture(&lbs,&ms,300,80,120);
  check(!captured.SkipPrice(w,buy,360,420,420,102,id));
  // Separate waits both remain enforceable; satisfying one never clears the other.
  Engine e;Context ctx;e.m1LBContext=&ctx;auto &z=e.m_htf_lbs[0];
  z.isBullish=buy;z.zoneLow=80;z.zoneHigh=120;z.setupTouchTime=100;
  CMarcoIndEntryFilter::Configure(IND_ENTRY_EITHER);
  e.m_setupIndEntry.Begin(90,110);e.m_setupIndEntry.Zone("ind",buy,95,105,120);e.m_setupIndEntry.End(120);
  check(e.SkipIndPivot(0,240,100,360));check(z.indWait.waiting);check(!z.opposingLBWait.waiting);
  e.m_setupOpposingLBEntry.Begin(90,110);e.m_setupOpposingLBEntry.Zone("lb",!buy,90,110,120);e.m_setupOpposingLBEntry.End(120);
  check(e.SkipIndPivot(0,240,100,360));check(z.indWait.waiting);check(z.opposingLBWait.waiting);
  ctx.indEntry.Observe(buy?"BL-CHoCH":"BR-CHoCH",420,480);
  check(!e.IndEntryReady(0,540,buy?89:111,600,600));
  ctx.opposingLBEntry.Observe(buy?"BL-CHoCH":"BR-CHoCH",420,480);
  check(e.IndEntryReady(0,540,buy?89:111,600,600));
  check(e.CheckIndWaitBoundary(0,600,buy?79:90,buy?110:121));check(z.isMitigated);
  CMarcoIndEntryFilter::Configure(IND_ENTRY_OFF);
 }
 CMarcoOpposingLBEntryFilter::Configure(OPPOSING_LB_ENTRY_OFF);
 std::cout<<"PASS: "<<checks<<" opposing-LB policy/integration checks\n";
}
'''
with tempfile.TemporaryDirectory(prefix='marco_opposing_lb_entry_') as directory:
    cpp, binary = Path(directory)/'test.cpp', Path(directory)/'test.exe'
    cpp.write_text(env['prefix'] + env['methods'] + cases)
    compiler = shutil.which('g++') or r'C:\MinGW\bin\g++.exe'
    subprocess.run([compiler, '-std=c++17', '-O2', str(cpp), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
