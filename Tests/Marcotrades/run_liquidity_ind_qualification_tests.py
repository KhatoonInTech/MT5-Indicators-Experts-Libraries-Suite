"""Test visualizer qualification using production MQL logic, with optional candle replay.

Usage: python Tests/Marcotrades/run_liquidity_ind_qualification_tests.py [m1.csv]
The optional CSV is the Nov 25-26 XAUUSDc export used to reproduce the reported zone.
No terminal connection or order execution.
"""
from pathlib import Path
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[2]
adapter=ROOT/'Tests/Marcotrades/replay_us30_context.py'
script=adapter.read_text().split("main = r'''",1)[0]
script=script.replace("'Marcotrades/Inducements.mqh'", "'Marcotrades/ind_distances.mqh', 'Marcotrades/ind_distance_engine.mqh', 'Marcotrades/liquidity_ind_qualification.mqh'")
env={'__file__':str(adapter)}
exec(compile(script,str(adapter),'exec'),env)
env['mock']+=r'''
struct MqlDateTime {int year,mon,day,hour,min,sec;};
bool TimeToStruct(datetime t,MqlDateTime &v){time_t n=t;auto a=*gmtime(&n);v={a.tm_year+1900,a.tm_mon+1,a.tm_mday,a.tm_hour,a.tm_min,a.tm_sec};return true;}
datetime StructToTime(MqlDateTime v){std::tm t{};t.tm_year=v.year-1900;t.tm_mon=v.mon-1;t.tm_mday=v.day;return std::mktime(&t);}
'''
main=r'''
int checks=0;
void check(bool ok){++checks;if(!ok){std::cerr<<"Failure "<<checks<<"\n";std::exit(1);}}
void event(CMarketStructure&ms,datetime t,string name){ms.all_event_times.Add(t);ms.all_event_names.Add(name);}
void setup(CLiquidityInducementLogic&ind,int threshold){ind.Init(threshold,0,false,false,false,false,false,false,true,0,false);}
CInducementZone* zone(CLiquidityInducementLogic&ind,bool bull){
 auto z=new CInducementZone();z->id="test";z->isBullish=bull;z->createdTime=100;z->zoneHigh=110;z->zoneLow=100;ind.m_zones.Add(z);return z;
}
void touches(CInducementZone*z,int n){z->touchCount=n;z->touchTimes.Clear();for(int i=0;i<n;i++)z->touchTimes.Add(120+10*i);z->lastTouchTime=120+10*(n-1);}
void replay(const char* csv);
int main(int argc,char**argv){
 for(bool bull:{false,true})for(int threshold:{2,3,5}){
  CLiquidityInducementLogic ind;setup(ind,threshold);CMarketStructure ms;auto z=zone(ind,bull);
  string opposing=bull?"BR-BOS":"BL-BOS",support=bull?"BL-CHoCH":"BR-CHoCH";
  event(ms,90,opposing);event(ms,150,support);
  datetime known=0;bool historical=false;
  touches(z,1);ind.QualifyForDisplay(0,&ms,160,220);
  check(!ind.DisplayReady(0,known,historical)&&!z->isInducement&&!z->structureRejected);
  touches(z,2);ind.QualifyForDisplay(0,&ms,180,240);
  check(z->structureBefore==(bull?-1:1)&&z->structureAfter==(bull?1:-1));
  check(ind.DisplayReady(0,known,historical)==(threshold==2));check(!historical);
  check(z->qualifiedTime==(threshold==2?240:0));
  // A later opposing structure cannot change the decision made at two touches.
  event(ms,300,opposing);touches(z,3);ind.QualifyForDisplay(0,&ms,300,360);
  check(!z->structureRejected);check(ind.DisplayReady(0,known,historical)==(threshold<=3));
  check(z->qualifiedTime==(threshold==2?240:threshold==3?360:0));
  touches(z,4);ind.QualifyForDisplay(0,&ms,360,420);
  check(ind.DisplayReady(0,known,historical)==(threshold<=3));
  // Fifth confirmed pivot becomes known on the mitigation candle.
  touches(z,5);z->isMitigated=true;z->mitigationTime=420;
  ind.QualifyForDisplay(0,&ms,420,480);
  check(ind.DisplayReady(0,known,historical));check(historical==(threshold==5));
  check(known==(threshold==2?240:threshold==3?360:480));
  check(z->isInducement==(threshold<=3));check(z->qualifiedTime==(threshold==2?240:threshold==3?360:0));
  check(z->inducementTime==(threshold==5?0:120+10*(threshold-1)));
  // Historical drawings cannot generate a liquidity block through the normal engine.
  CLiquidityBlockLogic lbs;check(lbs.GetContainingLiquidityBlock(z)==nullptr);
  ind.QualifyForDisplay(0,&ms,500,560);check(ind.DisplayReady(0,known,historical));
  check(known==(threshold==2?240:threshold==3?360:480));
  ind.ResetState();check(ind.m_zones.Total()==0&&!ind.DisplayReady(0,known,historical));
  auto fresh=zone(ind,bull);touches(fresh,1);ind.QualifyForDisplay(0,&ms,180,240);
  check(!ind.DisplayReady(0,known,historical)&&!fresh->isInducement);
 }
 for(bool bull:{false,true}){
  CLiquidityInducementLogic ind;setup(ind,5);CMarketStructure ms;auto z=zone(ind,bull);
  string opposing=bull?"BR-BOS":"BL-BOS",support=bull?"BL-BOS":"BR-BOS";
  event(ms,90,opposing);touches(z,2);ind.QualifyForDisplay(0,&ms,180,240);
  check(z->structureRejected&&!z->isInducement);
  event(ms,250,support);touches(z,5);ind.QualifyForDisplay(0,&ms,300,360);
  datetime known;bool historical;check(!ind.DisplayReady(0,known,historical)&&z->qualifiedTime==0);
  // No first-time structural validation after mitigation, including the same candle.
  CLiquidityInducementLogic late;setup(late,5);auto dead=zone(late,bull);touches(dead,5);
  dead->isMitigated=true;dead->mitigationTime=180;late.QualifyForDisplay(0,&ms,300,360);
  check(!late.DisplayReady(0,known,historical)&&!dead->isInducement&&dead->qualifiedTime==0);
  // Fifth touch confirmed later still displays only historical pre-mitigation evidence.
  CLiquidityInducementLogic delayed;setup(delayed,5);auto d=zone(delayed,bull);touches(d,2);
  delayed.QualifyForDisplay(0,&ms,300,360);d->isMitigated=true;d->mitigationTime=420;
  touches(d,4);delayed.QualifyForDisplay(0,&ms,420,480);check(!delayed.DisplayReady(0,known,historical));
  touches(d,5);delayed.QualifyForDisplay(0,&ms,600,660);
  check(delayed.DisplayReady(0,known,historical)&&historical&&known==660&&d->qualifiedTime==0);
  // Active five-touch candidate becomes eligible only at the fifth confirmation.
  CLiquidityInducementLogic active;setup(active,5);auto a=zone(active,bull);touches(a,2);
  active.QualifyForDisplay(0,&ms,300,360);touches(a,5);active.QualifyForDisplay(0,&ms,420,480);
  check(active.DisplayReady(0,known,historical)&&!historical&&a->qualifiedTime==480);
  // Process uses the new gate rather than the inherited threshold-dependent gate.
  CLiquidityInducementLogic pipeline;setup(pipeline,5);auto p=zone(pipeline,bull);touches(p,2);
  std::vector<datetime> time={300};std::vector<double> open={105},high={109},low={101},close={106};
  pipeline.Process(0,time,open,high,low,close,nullptr,&ms,nullptr,nullptr,nullptr,nullptr,nullptr,1);
  event(ms,350,opposing);touches(p,5);time[0]=420;
  pipeline.Process(0,time,open,high,low,close,nullptr,&ms,nullptr,nullptr,nullptr,nullptr,nullptr,1);
  check(p->isInducement&&!p->structureRejected&&p->qualifiedTime==480);
  // Preserve explicitly configured one-touch behavior.
  CLiquidityInducementLogic one;setup(one,1);auto single=zone(one,bull);touches(single,1);
  one.QualifyForDisplay(0,&ms,300,360);check(single->isInducement&&single->qualifiedTime==360);
 }
 std::cout<<"PASS: "<<checks<<" liquidity IND qualification checks\n";
 if(argc>1)replay(argv[1]);
}
'''

main+=r'''
void replay(const char* csv){
 for(int threshold:{2,3,5}){
 CMarketStructure::ConfigureConfirmation(MS_CONFIRM_OFF);
 Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
 ZigZag* zz=newInstance(settings);zz->zoneStartTime=1795651200;
 CMarketStructure ms;ms.Init(false,false);
 CDemandSupplyLogic ds;CSwingPOILogic sp;COrderBlockLogic ob;CFlipZoneLogic fz;CBreakerBlockLogic bb;CLiquidityInducementLogic ind;
 ind.Init(threshold,50,true,true,true,false,false,true,true,5,false);
 std::vector<datetime> times;std::vector<double> opens,highs,lows,closes;
 bool found=false; std::ifstream f(csv);check(f.good());string line;std::getline(f,line);int i=0,lastTouches=-1,lastFlags=-1;
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream s(line);
  datetime t;double o,h,l,c;long volume,real;int spread;s>>t>>o>>h>>l>>c>>volume>>spread>>real;
  times.push_back(t);opens.push_back(o);highs.push_back(h);lows.push_back(l);closes.push_back(c);
  zz->update(h,l,t,volume,i,true,false);ms.Update(i,times,highs,lows,closes,zz);
  if(t>=zz->zoneStartTime){
   ds.DetectPOIs(i,times,highs,lows,zz);ds.UpdateMitigation(c);
   sp.DetectPOIs(i,times,highs,lows,zz);sp.UpdateMitigation(c);
   ob.DetectPOIs(i,times,highs,lows,zz);ob.UpdateMitigation(c);
   fz.DetectFlipZones(i,times,highs,lows,closes,zz,&ms,&ds);fz.UpdateMitigation(c);
   bb.DetectBreakers(zz,&ds,&sp,&ob,&fz);bb.UpdateMitigation(h,l,t);
   ind.Process(i,times,opens,highs,lows,closes,zz,&ms,&ds,&sp,&ob,&fz,&bb,.1);
   for(int z=0;z<ind.m_zones.Total();z++){
    auto zone=(CInducementZone*)ind.m_zones.At(z);
    if(zone->id!="Demand / Supply_BEAR_1795655700")continue;
    found=true;datetime displayTime;bool historical;bool visible=ind.DisplayReady(z,displayTime,historical);
    if(zone->touchCount>=threshold){check(visible);check(!zone->structureRejected);check(zone->qualifiedTime==(threshold==2?1795656900:threshold==3?1795658820:0));}
    if(threshold==5&&zone->touchCount>=5)check(historical&&!zone->isInducement&&displayTime==1795659240);
    int flags=zone->isInducement+2*zone->structureRejected+4*zone->isMitigated;
    if(zone->touchCount==lastTouches && flags==lastFlags)continue;
    lastTouches=zone->touchCount;lastFlags=flags;
    std::cout<<"threshold="<<threshold<<" known="<<TimeToString(t+60)<<" touches="<<zone->touchCount<<" qualified="<<zone->isInducement<<" rejected="<<zone->structureRejected<<" mitigated="<<zone->isMitigated<<" before="<<zone->structureBefore<<" after="<<zone->structureAfter<<" bounds="<<std::fixed<<std::setprecision(3)<<zone->zoneLow<<".."<<zone->zoneHigh<<" visible="<<visible<<" historical="<<historical<<" displayTime="<<TimeToString(displayTime)<<" pivots=";
    for(int k=0;k<zone->touchTimes.Total();k++)std::cout<<TimeToString(zone->touchTimes.At(k))<<",";
    std::cout<<"\n";
   }
  }
  i++;
 }
 check(found);delete zz;
 }
}

'''

visual=(ROOT/'Indicators/Custom/Marcotrades/liquiduity_block.mq5').read_text(encoding='utf-8-sig')
assert 'CLiquidityInducementLogic* indLogic' in visual
assert 'new CLiquidityInducementLogic()' in visual
assert 'indLogic.DisplayReady(z,displayKnownAt,historicalOnly)' in visual
assert '(zone.isMitigated && !InpShowMitigatedInducement)' in visual
assert 'Historical only; threshold confirmed at/after mitigation' in visual
loop=visual[visual.index('   for(int i = start; i < window_count; i++)'):]
assert loop.index('if(is_last) continue;')<loop.index('ms.Update(')<loop.index('indLogic.Process(')
out=ROOT/'Tests/Marcotrades/_review';out.mkdir(exist_ok=True)
cpp,exe=out/'liquidity_ind_qualification.cpp',out/'liquidity_ind_qualification.exe'
cpp.write_text(env['mock']+env['source']+main,encoding='utf-8')
result=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if result.returncode:raise SystemExit(result.stderr)
result=subprocess.run([str(exe),*sys.argv[1:]],capture_output=True,text=True)
(out/'liquidity_ind_qualification_results.txt').write_text(result.stdout+result.stderr,encoding='utf-8')
print(result.stdout,end='')
if result.returncode:raise SystemExit(result.stderr or f'Exit code {result.returncode}')
