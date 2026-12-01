"""Gold directional IND policy: real zone state, aggregation and IND fill decision."""
from pathlib import Path
import subprocess,tempfile,re
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r'''",1)[0],str(adapter),'exec'),env)
context=env['env']
def method(name):
 s=env['method'](name).replace('m_sim.','m_sim->').replace('datetime attempts[];','std::vector<datetime> attempts;')
 s=s.replace('m_tradeTF,m_sim->indHtf,','m_tradeTF,*m_sim->indHtf,')
 return s
cases=r'''
const int ENTRY_TF_LB=0;
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
struct SMarcoPivotEntry {datetime pivot=0,confirmed=0;double level=100;bool nextOpen=false;};
struct CMarcoPivotEntry {
 static bool enabled,canPrepare,crossed; static double fill;static bool edge;
 static bool Enabled(){return enabled;}
 static bool Prepare(SMarcoPivotEntry&,string,int,bool,datetime,datetime,datetime){return canPrepare;}
 static bool Bar(SMarcoPivotEntry&,bool,double,double hi,double lo,double,double& px,bool& intrabar,double& ah,double& al){px=fill;intrabar=edge;ah=hi;al=lo;return crossed;}
};
bool CMarcoPivotEntry::enabled=true,CMarcoPivotEntry::canPrepare=true,CMarcoPivotEntry::crossed=true,CMarcoPivotEntry::edge=false;
double CMarcoPivotEntry::fill=100;
struct SBacktestPivotConfirmation {datetime pivotTime=100,availableTime=200;double price=90;bool isHigh=false;};
struct Cached {int direction=1;double openPrice=100,goldSweepEntryPivot=90;bool isBullish=true,isMitigated=false,sourceActive=true;int touchCount=0;datetime mitigationTime=0;};
struct Sim {
 CInducementLogic goldGuardIndHtf;CInducementLogic* indHtf=nullptr;ZigZag* zzHtf=nullptr;
 std::vector<datetime> run_time={200};std::vector<double>run_open={100},run_high={105},run_low={95},run_close={102};
 datetime endTime=300;double spreadVal=1;
};
class Candidate {public:
 bool m_activeIndEntryOverride=true,m_activeIndBlockade=true;int m_tradeTF=1,m_entryTF=0;string m_symbol="X";
 Sim* m_sim=nullptr;CMarcoM1LBContext* m1LBContext=nullptr;ZigZag* zzEntry=nullptr;
 std::vector<Cached>m_htf_lbs={Cached{}},m_trades={Cached{}};
 std::vector<SBacktestPivotConfirmation>m_m1PivotConfirmations={SBacktestPivotConfirmation{}},m_pivotConfirmations={SBacktestPivotConfirmation{}};
 bool hasPivot=true;
 int EntryFrame(){return 1;}int ExecutionTF(){return 1;}
 int IndPivotAttempts(int,datetime,ZigZag*,bool,std::vector<datetime>&out){out.clear();if(hasPivot)out.push_back(100);return out.size();}
'''+method('GoldActiveIndGate')+method('GoldDirectionalIndCandidate')+method('GoldConversionIndPresent')+method('GoldBreakevenIndPresent')+r'''
};
CInducementZone* zone(CInducementLogic& pool,bool bull,double low,double high){
 auto z=new CInducementZone();z->id=bull?"BL":"BR";z->isBullish=bull;z->isInducement=true;
 z->structureRejected=false;z->isMitigated=false;z->qualifiedTime=60;z->zoneLow=low;z->zoneHigh=high;
 pool.m_zones.Add(z);return z;
}
int main(){
 for(bool bull:{false,true})for(bool buy:{false,true})for(double px:{1.,80.,90.,100.,110.,120.,100000.}){
  int expect=(bull?px>=110:px<=90)?(bull==buy?-1:1):0;
  CHECK(CGoldDeVanciEntry::ActiveIndDirection(buy,px,bull,90,110)==expect);
 }
 CHECK(CGoldDeVanciEntry::ActiveIndDirection(true,0,true,90,110)==0);
 CHECK(CGoldDeVanciEntry::ActiveIndDirection(true,120,true,110,90)==0);
 CHECK(CGoldDeVanciEntry::ActiveIndDirection(false,3453.019,false,3516.304,3523.469)==-1);
 CHECK(CGoldDeVanciEntry::ActiveIndDirection(true,3598,true,3551.334,3564.002)==-1);
 // Exit geometry includes enclosing and either original reference, with no distance limit.
 for(bool buy:{false,true})for(bool bull:{false,true})for(double entry:{70.,90.,100.,110.,130.})for(double pivot:{0.,80.,100.,120.}){
  bool expected=bull==buy&&((buy?entry>=90:entry<=110)||(pivot>0&&(buy?pivot>=90:pivot<=110)));
  CHECK(CGoldDeVanciEntry::ConversionIndAtReference(buy,entry,pivot,bull,90,110)==expected);
 }
 // Setup/entry TF, both pools, qualifications and mitigation close availability.
 for(int tf:{1,3,15})for(int pool=0;pool<4;pool++)for(bool buy:{false,true})for(int state=0;state<8;state++){
  CMarcoM1LBContext ctx(tf);Sim sim;CInducementLogic normal;sim.indHtf=&normal;
  Candidate c;c.m_tradeTF=tf;c.m_sim=&sim;c.m1LBContext=&ctx;
  CInducementLogic* target=pool==0?&ctx.goldGuardInd:pool==1?ctx.ind:pool==2?&sim.goldGuardIndHtf:&normal;
  auto z=zone(*target,buy,buy?80:110,buy?90:120);datetime now=3600;
  if(state==1)z->isInducement=false;
  if(state==2)z->structureRejected=true;
  if(state==3)z->qualifiedTime=now+1;
  if(state==4)z->qualifiedTime=0;
  if(state>=5){z->isMitigated=true;z->mitigationTime=now-PeriodSeconds(tf)+(state==6?1:0);}
  if(state==7)z->mitigationTime=0;
  bool active=state==0||state==6;
  CHECK(c.GoldActiveIndGate(buy,100,now)==(active?-1:0));
  CHECK(c.GoldActiveIndGate(!buy,100,now)==(active?1:0));
  c.m_activeIndEntryOverride=c.m_activeIndBlockade=false;CHECK(c.GoldActiveIndGate(buy,100,now)==0);
  c.m_trades[0].direction=buy?1:-1;c.m_trades[0].goldSweepEntryPivot=buy?90:110;
  string conversionZone="";CHECK(c.GoldConversionIndPresent(0,now,conversionZone)==active);
 }
 // Breakeven containment: inclusive boundaries, correct side, all pools and historical validity.
 for(int tf:{1,3,15})for(int pool=0;pool<4;pool++)for(bool buy:{false,true})for(int state=0;state<8;state++)for(double entry:{89.,90.,100.,110.,111.}){
  CMarcoM1LBContext ctx(tf);Sim sim;CInducementLogic normal;sim.indHtf=&normal;
  Candidate c;c.m_tradeTF=tf;c.m_sim=&sim;c.m1LBContext=&ctx;
  c.m_activeIndEntryOverride=c.m_activeIndBlockade=false;
  c.m_trades[0].direction=buy?1:-1;c.m_trades[0].openPrice=entry;
  CInducementLogic* target=pool==0?&ctx.goldGuardInd:pool==1?ctx.ind:pool==2?&sim.goldGuardIndHtf:&normal;
  auto z=zone(*target,buy,90,110);datetime now=3600;
  if(state==1)z->isInducement=false;
  if(state==2)z->structureRejected=true;
  if(state==3)z->qualifiedTime=now+1;
  if(state==4)z->qualifiedTime=0;
  if(state>=5){z->isMitigated=true;z->mitigationTime=now-PeriodSeconds(tf)+(state==6?1:0);}
  if(state==7)z->mitigationTime=0;
  string id="";CHECK(c.GoldBreakevenIndPresent(0,now,id)==((state==0||state==6)&&entry>=90&&entry<=110));
  z->isBullish=!buy;CHECK(!c.GoldBreakevenIndPresent(0,now,id));
 }
 // A second overlapping zone keeps the hold after the first is mitigated.
 for(bool buy:{false,true}){
  Candidate c;Sim sim;CInducementLogic normal;sim.indHtf=&normal;c.m_sim=&sim;c.m_trades[0].direction=buy?1:-1;
  auto a=zone(normal,buy,90,110);auto b=zone(sim.goldGuardIndHtf,buy,95,105);string id="";
  CHECK(c.GoldBreakevenIndPresent(0,200,id));a->isMitigated=true;a->mitigationTime=140;
  CHECK(c.GoldBreakevenIndPresent(0,200,id));b->isMitigated=true;b->mitigationTime=140;
  CHECK(!c.GoldBreakevenIndPresent(0,200,id));
 }
 // Conflict between timeframes: forbidden direction beats permitted direction.
 for(bool buy:{false,true}){
  Candidate c;Sim sim;CInducementLogic normal;sim.indHtf=&normal;CMarcoM1LBContext ctx(1);c.m_sim=&sim;c.m1LBContext=&ctx;
  zone(ctx.goldGuardInd,!buy,buy?110:80,buy?120:90);
  CHECK(c.GoldActiveIndGate(buy,100,200)==1);
  auto z=zone(normal,buy,buy?80:110,buy?90:120);CHECK(c.GoldActiveIndGate(buy,100,200)==-1);
  z->isMitigated=true;z->mitigationTime=140;CHECK(c.GoldActiveIndGate(buy,100,200)==1);
 }
 // All four switch combinations, both sides, blocking-only, permitting-only and conflicting zones.
 for(bool entry:{false,true})for(bool blockade:{false,true})for(bool buy:{false,true})for(int zones=0;zones<4;zones++){
  Candidate c;Sim sim;CInducementLogic normal;sim.indHtf=&normal;c.m_sim=&sim;
  c.m_activeIndEntryOverride=entry;c.m_activeIndBlockade=blockade;
  if(zones&1)zone(normal,buy,buy?80:110,buy?90:120);
  if(zones&2)zone(normal,!buy,buy?110:80,buy?120:90);
  int expected=blockade&&(zones&1)?-1:entry&&(zones&2)?1:0;
  CHECK(c.GoldActiveIndGate(buy,100,200)==expected);
  c.m_htf_lbs[0].isBullish=buy;c.m_pivotConfirmations[0].isHigh=!buy;
  c.m_pivotConfirmations[0].price=buy?90:110;
  CMarcoPivotEntry::crossed=true;CMarcoPivotEntry::edge=false;CMarcoPivotEntry::fill=100;
  datetime p=0,cf=0;double price=0,bid=0,ask=0,ah=0,al=0;bool intrabar=false;
  CHECK(c.GoldDirectionalIndCandidate(0,0,70,71,p,price,cf,bid,ask,intrabar,ah,al)==expected);
  CHECK(c.m_htf_lbs[0].isMitigated==(expected<0));
 }
 // Real candidate method: exact edge price, no fill yet, rejection consumption, neutral/off.
 for(bool buy:{false,true})for(bool permitted:{false,true})for(int scenario=0;scenario<7;scenario++){
  Candidate c;Sim sim;CInducementLogic normal;sim.indHtf=&normal;c.m_sim=&sim;
  c.m_htf_lbs[0].isBullish=buy;c.m_pivotConfirmations[0].isHigh=!buy;
  c.m_pivotConfirmations[0].price=buy?90:110;
  bool bull=permitted?!buy:buy;auto z=zone(normal,bull,bull?80:110,bull?90:120);
  CMarcoPivotEntry::fill=100;CMarcoPivotEntry::crossed=true;CMarcoPivotEntry::edge=false;
  if(scenario==1)c.m_activeIndEntryOverride=c.m_activeIndBlockade=false;
  if(scenario==2)c.hasPivot=false;
  if(scenario==3)CMarcoPivotEntry::crossed=false;
  if(scenario==4)z->isMitigated=true,z->mitigationTime=140;
  if(scenario==5){CMarcoPivotEntry::edge=true;sim.endTime=250;}
  if(scenario==6){CMarcoPivotEntry::edge=true;if(buy)sim.run_low[0]=89;else sim.run_high[0]=111,sim.run_close[0]=98;}
  datetime p=0,cf=0;double price=0,bid=0,ask=0,ah=0,al=0;bool intrabar=false;
  int result=c.GoldDirectionalIndCandidate(0,0,70,71,p,price,cf,bid,ask,intrabar,ah,al);
  int expected=scenario==1||scenario==4?0:scenario>=2?2:permitted?1:-1;
  CHECK(result==expected);CHECK(CTradeRejection::Used(c.m_htf_lbs[0].touchCount,c.m_htf_lbs[0].isMitigated)==(result<0));
  if(result==1||result==-1){CHECK(bid==100&&ask==101&&p==100&&cf==200);}
 }
 std::cout<<checks<<" Gold active IND directional checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_active_ind_direction_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text(context['mock']+context['source']+cases)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
