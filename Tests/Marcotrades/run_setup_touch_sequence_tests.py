"""Confirmed setup-TF three-pivot touch gate, extracted from both production engines.

Uses deterministic pivot deliveries, including projections and replacements.
No terminal trading, no change to ZigZag calculation.
"""
from pathlib import Path
import re, shutil, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
base=root/'Tests/Marcotrades/run_m1_touch_tests.py'
env={'__file__':str(base)}
exec(compile(base.read_text().split("cases = r")[0],str(base),'exec'),env)

def method(source,name):
    start=re.search(r'   (?:void|bool|datetime|int)\s+'+name+r'\(',source).start()
    end=source.index('{',start)+1;depth=1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end]

names=('SetupTouchSequenceReady','SetupTouchPivotCutoff','SetupTouched','ObserveSetupTouch',
       'ObserveRejectionTouch','ArmM1Entry','CapturePivotConfirmations','CountTouchingPivots')
live=env['live'];back=env['back']
for name in names:
    assert method(live,name)==method(back,name),name
for source in (live,back):
    scan=source[source.index('pivotTouches = CountTouchingPivots(isBull, zHigh, zLow, buffer,'):]
    assert 'SetupTouchPivotCutoff(k)' in scan[:250]
    assert 'else if(latest<=SetupTouchPivotCutoff(k))' in source
    assert '!SetupTouched(k,now)' in method(source,'ObserveOpposingEntry')
    assert source.count('setupTouchSampleTime = 0;')==source.count('setupTouchTime = 0;')

prefix=env['prefix'].replace('bool SetupTouchSequenceReady(int,datetime){return true;}','')
prefix=prefix.replace('datetime setupTouchSampleTime=0,','datetime rejectionTouchTime=0,rejectionHTFTouchTime=0,setupTouchSampleTime=0,')
parts=[prefix.split('class Engine {public:')[0]]
for source,cls in ((live,'LiveGate'),(back,'ReplayGate')):
    body='\n'.join(method(source,name) for name in names)
    for pointer in ('zzHtfRef','zz','pv'):
        body=body.replace(pointer+'.',pointer+'->')
    parts.append(prefix[prefix.index('class Engine {public:'):].replace('class Engine','class '+cls)+body+'\n};')
parts.append(r'''
int checks=0;
void checkAt(bool ok,int line){++checks;if(!ok){std::cerr<<"touch sequence check "<<checks<<" line "<<line<<" failed\n";std::exit(1);}}
#define check(x) checkAt((x),__LINE__)
template<class E>void seed(E &e,bool bull,int tf){
 e.m_tradeTF=tf;auto &z=e.m_htf_lbs[0];z.isBullish=bull;
 z.entryTriggerTime=z.confirmedTime=3600;z.zoneLow=100;z.zoneHigh=110;
 int s=tf*60;
 e.m_pivotConfirmations={{3600,105,bull,3600+s},{3600+s,105,!bull,3600+2*s},{3600+2*s,105,bull,3600+3*s}};
}
template<class E>void run(){
 for(bool bull:{false,true})for(int tf:{1,2,3,5,15}){
  int s=tf*60;datetime q=3600,t=q+3*s;
  E e;seed(e,bull,tf);auto &z=e.m_htf_lbs[0];
  // Exactly one confirmed three-pivot sequence, qualifying candle inclusive.
  check(e.SetupTouchSequenceReady(0,t));check(e.SetupTouchSequenceReady(0,t+s-1));
  check(!e.SetupTouched(0,t)); // readiness is not contact
  e.ObserveSetupTouch(0,t,111,112,t);check(!e.SetupTouched(0,t));
  e.ObserveSetupTouch(0,t,bull?110:100,bull?110:100,t+60);
  check(!e.SetupTouched(0,t+59));check(e.SetupTouched(0,t+60));
  check(z.setupTouchSampleTime==t);check(e.SetupTouchPivotCutoff(0)==t-1);
  // The touch candle itself cannot supply a pivot, even if delivered later.
  E same;seed(same,bull,tf);same.m_pivotConfirmations[2].pivotTime=t;
  check(!same.SetupTouchSequenceReady(0,t));
  // A pivot confirmed during this setup candle cannot validate its early contact.
  E late;seed(late,bull,tf);late.m_pivotConfirmations[2].availableTime=t+1;
  check(!late.SetupTouchSequenceReady(0,t));check(!late.SetupTouchSequenceReady(0,t+s-1));
  late.ObserveSetupTouch(0,t,105,105,t+s);check(!late.SetupTouched(0,t+s));
  late.ArmM1Entry(0,t,105,105);check(late.m_htf_lbs[0].m1TouchTime==0);
  late.ObserveRejectionTouch(0,t,105,105,t+s,1);
  check(late.m_htf_lbs[0].rejectionTouchTime==0);check(!late.m_htf_lbs[0].isMitigated);
  check(late.m_htf_lbs[0].touchCount==0);
  // Later fresh contact can be accepted. No new LB or qualification required.
  late.ObserveSetupTouch(0,t+s,111,112,t+s);check(!late.SetupTouched(0,t+s));
  late.ArmM1Entry(0,t+s,105,105);check(late.SetupTouched(0,t+s));
  check(late.m_htf_lbs[0].m1TouchTime==t+s);check(late.m_htf_lbs[0].touchCount==0);
  late.ObserveRejectionTouch(0,t,105,105,t+2*s,1);
  check(late.m_htf_lbs[0].rejectionTouchTime==0);
  late.ObserveRejectionTouch(0,t+s,105,105,t+2*s,tf);
  check((tf==1?late.m_htf_lbs[0].rejectionTouchTime:late.m_htf_lbs[0].rejectionHTFTouchTime)==t+2*s);
  for(int missing:{0,1,2}){
   E a;seed(a,bull,tf);a.m_pivotConfirmations[missing].availableTime=0;
   check(!a.SetupTouchSequenceReady(0,t));a.ArmM1Entry(0,t,105,105);
   check(!a.SetupTouched(0,t));check(a.m_htf_lbs[0].m1TouchTime==0);
  }
  E onlyM1;seed(onlyM1,bull,tf);onlyM1.m_m1PivotConfirmations=onlyM1.m_pivotConfirmations;
  onlyM1.m_pivotConfirmations.clear();check(!onlyM1.SetupTouchSequenceReady(0,t));
  E old;seed(old,bull,tf);old.m_pivotConfirmations[0].pivotTime=q-1;
  check(!old.SetupTouchSequenceReady(0,t));
  E duplicate;seed(duplicate,bull,tf);duplicate.m_pivotConfirmations[1].pivotTime=q;
  check(!duplicate.SetupTouchSequenceReady(0,t));
  E wrong;seed(wrong,bull,tf);for(auto &v:wrong.m_pivotConfirmations)v.isHigh=!v.isHigh;
  check(!wrong.SetupTouchSequenceReady(0,t));
  E later;seed(later,bull,tf);for(auto &v:later.m_pivotConfirmations){v.pivotTime+=s;v.availableTime+=s;}
  check(!later.SetupTouchSequenceReady(0,t));check(later.SetupTouchSequenceReady(0,t+s));
  // Ineligible source states never acquire a valid touch.
  for(int state:{0,1,2,3}){
   E a;seed(a,bull,tf);auto &b=a.m_htf_lbs[0];
   if(state==0)b.sourceActive=false;if(state==1)b.isMitigated=true;
   if(state==2)b.touchCount=1;if(state==3)b.entryTriggerTime=0;
   a.ArmM1Entry(0,t,105,105);check(!a.SetupTouched(0,t));check(b.m1TouchTime==0);
  }
  // Capture uses actual endpoints and clears projections; replacing an endpoint
  // resets its availability, so it cannot retroactively validate an old candle.
  E cap;seed(cap,bull,tf);cap.m_pivotConfirmations.clear();ZigZag zz;
  Pivot a{bull,{q,105}},b{!bull,{q+s,105}},c{bull,{q+2*s,105}};
  zz.pivots.values={&a,&b,&c};zz.projection=&c;cap.CapturePivotConfirmations(&zz,t);
  check(!cap.SetupTouchSequenceReady(0,t));zz.projection=nullptr;
  c.ln="ZZ_Proj";cap.CapturePivotConfirmations(&zz,t);check(!cap.SetupTouchSequenceReady(0,t));
  c.ln="confirmed";cap.CapturePivotConfirmations(&zz,t);check(cap.SetupTouchSequenceReady(0,t));
  c.end.price+=1;cap.CapturePivotConfirmations(&zz,t+1);check(!cap.SetupTouchSequenceReady(0,t));
  check(cap.SetupTouchSequenceReady(0,t+s));
  cap.CapturePivotConfirmations(&zz,t+2*s);check(cap.m_pivotConfirmations[2].availableTime==t+1);
  zz.pivots.values.pop_back();cap.CapturePivotConfirmations(&zz,t+2*s);check(!cap.SetupTouchSequenceReady(0,t+2*s));
  // Ignored early contact pivots must not consume the later accepted setup.
  E count;seed(count,bull,tf);count.ObserveSetupTouch(0,t,105,105,t);
  Pivot early{!bull,{q+s,105}},touch{!bull,{t,105}};
  zz.pivots.values={&early,&touch};count.m_pivotConfirmations.clear();count.CapturePivotConfirmations(&zz,t+s);
  datetime pt=0,ct=0;double price=0;
  check(count.CountTouchingPivots(bull,110,100,0,count.SetupTouchPivotCutoff(0),t+s,&zz,pt,price,ct)==1);
  check(pt==t);check(price==105);check(ct==t+s);
 }
}
int main(){run<LiveGate>();run<ReplayGate>();std::cout<<"PASS: "<<checks<<" setup touch sequence assertions (live + replay)\n";}
''')
with tempfile.TemporaryDirectory(prefix='marco_setup_touch_test_') as folder:
    cpp=Path(folder)/'test.cpp';exe=Path(folder)/'test.exe'
    cpp.write_text('\n'.join(parts),encoding='utf-8')
    compiler=shutil.which('g++') or r'C:\MinGW\bin\g++.exe'
    subprocess.run([compiler,'-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
    # Regression proof: accepting contact without the sequence must fail.
    broken='\n'.join(parts).replace('if(!SetupTouchSequenceReady(k,sampleTime)) return;', '// old unrestricted contact')
    cpp.write_text(broken,encoding='utf-8')
    subprocess.run([compiler,'-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    result=subprocess.run([str(exe)],capture_output=True,text=True)
    assert result.returncode!=0 and 'touch sequence check' in result.stderr
    print('PASS: restoring unrestricted early contact fails the regression')
