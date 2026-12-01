"""Outermost setup-LB selection and actual live/replay touch gates, offline."""
from pathlib import Path
import re, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
def method(s,name):
    start=re.search(r'   (?:static )?(?:void|bool|int|datetime)\s+'+name+r'\(',s).start()
    end=s.index('{',start)+1; depth=1
    while depth:
        depth+=(s[end]=='{')-(s[end]=='}');end+=1
    return s[start:end]
mock=r'''
#include <algorithm>
#include <cmath>
#include <cfloat>
#include <iostream>
#include <string>
using datetime=long long;using string=std::string;
double MathMax(double a,double b){return std::max(a,b);}double MathAbs(double a){return std::abs(a);}
bool MathIsValidNumber(double a){return std::isfinite(a);}int PeriodSeconds(int tf){return tf*60;}
string EnumToString(int tf){return std::to_string(tf);}string TimeToString(datetime,int){return "time";}
const int TIME_DATE=1,TIME_SECONDS=2,SL_BUFFER_PIP_SIZE=0;
template<class... A>void PrintFormat(A...){}template<class T>void ZeroMemory(T &t){t=T{};}
struct CMarcoSymbolUnits{static bool Buffer(double p,double pip,double &v){v=p*pip;return v>=0;}};
struct CMarcoSLBuffer{static int mode;static double percent;static bool validConfig;
'''
sl=(root/'Include/Custom/Marcotrades/sl_buffer.mqh').read_text(encoding='utf-8-sig')
parts=[mock+method(sl,'Distance')+'};\nint CMarcoSLBuffer::mode=0;double CMarcoSLBuffer::percent=1;bool CMarcoSLBuffer::validConfig=true;']
stack=(root/'Include/Custom/Marcotrades/lb_stack.mqh').read_text()
parts.append(re.sub(r'^#include.*$','',stack,flags=re.M))
parts.append(r'''
struct CTradeRejection{static bool Intersects(double l,double h,double zl,double zh){return l<=zh&&h>=zl;}};
struct CMarcoIndEntryFilter{static void Reset(int &n){n=0;}};
struct CMarcoOpposingLBEntryFilter{static void Reset(int &n){n=0;}};
struct Zone{string id,stackWaitId;bool isBullish=true,sourceActive=true,isMitigated=false;int touchCount=0;
 double zoneLow=100,zoneHigh=110,m1PivotPrice=0;datetime entryTriggerTime=60,stackBlockedThrough=0;
 datetime setupTouchTime=0,setupTouchSampleTime=0,firstTouchTime=0,m1TouchTime=0,rejectionTouchTime=0,rejectionHTFTouchTime=0,m1PivotTime=0,m1ConfirmTime=0;
 int opposingWait=0,pivotEntry=0,pivotWatch=0,indWait=0,opposingLBWait=0;};
''')
names=('OutermostLB','StackTouchAllowed','SetupTouched','ObserveSetupTouch')
bodies=[]
for name,cls in [('marco_live_auto','Live'),('marco_backtest','Replay')]:
    src=(root/f'Include/Custom/Marcotrades/{name}.mqh').read_text(encoding='utf-8-sig')
    body='\n'.join(method(src,n) for n in names);bodies.append(body)
    parts.append('class '+cls+r'''{public:
 Zone m_htf_lbs[8];int m_htf_lb_count=3,m_tradeTF=2;double m_slBufferPips=5;string m_symbol="TEST";
 double filterSpread=0;double EntryFilterSpread(){return filterSpread;}
 bool sequence=true;int nearbyCalls=0;double GetPipSize(string){return 1;}
 bool EntryUnavailable(int k){return m_htf_lbs[k].isMitigated||m_htf_lbs[k].touchCount>0;}
 bool NearbyPending(int){return false;}bool SetupTouchSequenceReady(int,datetime){return sequence;}
 void ObserveNearbyInd(int,datetime){nearbyCalls++;}
'''+body+'};')
assert bodies[0]==bodies[1], 'Live/replay gates diverged'
parts.append(r'''
int checks=0;
void checkAt(bool ok,int line){++checks;if(!ok){std::cerr<<"failed "<<line<<" check "<<checks<<"\n";exit(1);}}
#define check(x) checkAt((x),__LINE__)
template<class E>void seed(E &e,bool bull){
 CMarcoLBStack::Configure(true);CMarcoSLBuffer::mode=0;
 for(int i=0;i<3;i++){auto &z=e.m_htf_lbs[i];z.id=std::to_string(i);z.isBullish=bull;
 z.zoneLow=bull?100-i*15:100+i*15;z.zoneHigh=z.zoneLow+10;}
}
template<class E>void run(bool bull){
 E e;seed(e,bull);
 check(e.OutermostLB(0,1000)==2); // two five-unit gaps; last is beyond initial buffer
 check(e.OutermostLB(1,1000)==2);check(e.OutermostLB(2,1000)==2);
 e.ObserveSetupTouch(0,1000,100,110,1000);check(!e.SetupTouched(0,1000));check(e.nearbyCalls==0);
 check(e.m_htf_lbs[0].touchCount==0 && e.m_htf_lbs[0].stackWaitId=="2");
 auto &last=e.m_htf_lbs[2];
 // Gap beyond zone is not contact; existing three-pivot sequence still applies.
 e.ObserveSetupTouch(2,1000,last.zoneHigh+1,last.zoneHigh+2,1000);check(!e.SetupTouched(2,1000));
 e.sequence=false;e.ObserveSetupTouch(2,1000,last.zoneLow,last.zoneHigh,1000);check(!e.SetupTouched(2,1000));
 e.sequence=true;e.ObserveSetupTouch(2,1020,last.zoneLow,last.zoneHigh,1020);check(e.SetupTouched(2,1020));check(e.nearbyCalls==1);
 // Input off restores the earlier-zone valid touch.
 CMarcoLBStack::Configure(false);e.ObserveSetupTouch(0,1020,100,110,1020);check(e.SetupTouched(0,1020));
 CMarcoLBStack::Configure(true);check(!e.SetupTouched(0,1080));
 check(e.m_htf_lbs[0].setupTouchTime==0 && e.m_htf_lbs[0].stackBlockedThrough==1080);
 // Removal does not revive a blocked historical sample or consume the cluster.
 e.m_htf_lbs[1].sourceActive=false;e.m_htf_lbs[2].isMitigated=true;
 e.ObserveSetupTouch(0,1020,100,110,1140);check(!e.SetupTouched(0,1140));
 e.ObserveSetupTouch(0,1140,100,110,1140);check(e.SetupTouched(0,1140));check(e.m_htf_lbs[0].touchCount==0);
 // Known and entry-qualified sources only; ignore other direction and used LBs.
 for(int mode=0;mode<5;mode++){
  E x;seed(x,bull);x.m_htf_lb_count=2;auto &n=x.m_htf_lbs[1];
  if(mode==0)n.entryTriggerTime=0;if(mode==1)n.entryTriggerTime=1000;
  if(mode==2)n.isBullish=!bull;if(mode==3)n.touchCount=1;if(mode==4)n.sourceActive=false;
  check(x.OutermostLB(0,1000)==0);
 }
 // Registry order does not alter chained selection.
 E shuffled;seed(shuffled,bull);std::swap(shuffled.m_htf_lbs[1],shuffled.m_htf_lbs[2]);check(shuffled.OutermostLB(0,1000)==1);
 // Outside configured vicinity breaks the chain.
 E far;seed(far,bull);far.m_slBufferPips=2.49;check(far.OutermostLB(0,1000)==0);
 // Price percentage uses each successive LB boundary, not a future entry price.
 E pct;seed(pct,bull);pct.m_htf_lb_count=2;CMarcoSLBuffer::mode=1;
 CMarcoSLBuffer::percent=bull?2.5:2.5/110*100;check(pct.OutermostLB(0,1000)==1);
 CMarcoSLBuffer::percent=2;check(pct.OutermostLB(0,1000)==0);

 // A single spread bridges the remaining gap in pip and percentage modes.
 for(int mode:{0,1}){
  E padded;seed(padded,bull);padded.m_htf_lb_count=2;padded.m_slBufferPips=2;
  CMarcoSLBuffer::mode=mode;CMarcoSLBuffer::percent=2.0/(bull?100:110)*100;
  padded.filterSpread=0.999;check(padded.OutermostLB(0,1000)==0);
  padded.filterSpread=1;check(padded.OutermostLB(0,1000)==1);
  padded.filterSpread=0.5;check(padded.OutermostLB(0,1000)==0); // not double-counted
  padded.filterSpread=-1;check(padded.OutermostLB(0,1000)==0);
  padded.filterSpread=NAN;check(padded.OutermostLB(0,1000)==0);
 }
 // USTEC's 60.51 gap now fits twice 0.2% plus the replay's 1.12 spread.
 E ustec;seed(ustec,false);ustec.m_htf_lb_count=2;
 ustec.m_htf_lbs[0].zoneLow=26718.79;ustec.m_htf_lbs[0].zoneHigh=26753.28;
 ustec.m_htf_lbs[1].zoneLow=26813.79;ustec.m_htf_lbs[1].zoneHigh=26834.79;
 CMarcoSLBuffer::mode=1;CMarcoSLBuffer::percent=0.2;ustec.filterSpread=1.12;
 check(ustec.OutermostLB(0,1000)==1);
 ustec.m_htf_lbs[1].zoneLow=26861.41312;ustec.m_htf_lbs[1].zoneHigh=26880;
 check(ustec.OutermostLB(0,1000)==1);
 ustec.m_htf_lbs[1].zoneLow=26861.414;check(ustec.OutermostLB(0,1000)==0);
 // Duplicate zones do not produce a cycle.
 E dup;seed(dup,bull);dup.m_htf_lb_count=2;dup.m_htf_lbs[1].zoneLow=100;dup.m_htf_lbs[1].zoneHigh=110;
 check(dup.OutermostLB(0,1000)==0);
}
int main(){for(bool bull:{false,true}){run<Live>(bull);run<Replay>(bull);}std::cout<<checks<<" LB stack checks passed\n";}
''')
# Configuration reaches every LB-entry front and the helper; Gold is IND-entry based.
fronts=['Experts/Custom EAs/Marcotrades/marco_live_auto_ea.mq5','Experts/Custom EAs/Backtesting/marco_backtest_ea.mq5','Indicators/Custom/Marcotrades/marco_backtest_trades.mq5']
for f in fronts:
    s=(root/f).read_text(encoding='utf-8-sig')
    assert re.search(r'input bool\s+InpWaitForOutermostLBTouch\s*=\s*true',s)
    assert 'CMarcoLBStack::Configure(InpWaitForOutermostLBTouch)' in s
cfg=(root/'Include/Custom/Marcotrades/recovery_config.mqh').read_text()
assert 'FileWrite(f,"InpWaitForOutermostLBTouch"' in cfg
assert 'FileReadString(f)=="InpWaitForOutermostLBTouch"' in cfg
assert 'CMarcoLBStack::Configure(worker_cfg.InpWaitForOutermostLBTouch)' in (root/'Experts/Custom EAs/Marcotrades/marco_recovery_worker.mq5').read_text()
with tempfile.TemporaryDirectory(prefix='lb_stack_') as tmp:
    p=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe';p.write_text('\n'.join(parts))
    subprocess.run([r'C:/MinGW/bin/g++.exe','-std=c++17','-O2',str(p),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
