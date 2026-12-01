int checks=0;
#define CHECK(x) do { ++checks; if(!(x)){std::cerr<<"Ladder line "<<__LINE__<<": "<<#x<<"\n";std::exit(1);} } while(0)
void eq(double a,double b){++checks;if(std::abs(a-b)>=1e-8){std::cerr<<"check "<<checks<<" expected "<<b<<" got "<<a<<"\n";std::exit(1);}}
void reset(){files.clear();handles.clear();volume=4;sl=90;tp=140;bid=ask=100;sends=mode=0;step=.01;clockNow=1000;enabled=modifyAllowed=true;}
SMarcoLiveTPState load(){SMarcoLiveTPState s;CHECK(CMarcoLiveStagedTP::Load(magic,identifier,s));return s;}
SMarcoLiveTPState setup(bool buy,double rr,double lots=4){
 reset();volume=lots;sl=buy?90:110;tp=100+(buy?1:-1)*rr*10;
 SMarcoLiveTPState s{};s.pendingStage=-1;s.lots=lots;s.riskCash=lots*10;
 CHECK(CMarcoStagedTP::Build(s.plan,buy,100,sl,0,0,rr,2,0,.01,2));
 CMarcoStagedTP::FitLadderVolumes(s.plan,lots,.01,.01);
 CHECK(CMarcoLiveStagedTP::Save(magic,identifier,s));return s;
}
void run(CTrade&t,double quote){bid=ask=quote;CMarcoLiveStagedTP::Manage(t,magic,identifier,"TEST",false,0,1,0,4);}
int main(){CTrade trade;
 for(bool buy:{false,true}){
  int d=buy?1:-1;auto s=setup(buy,4);
  eq(s.plan.count,4);eq(files[CMarcoLiveStagedTP::Path(magic,identifier)].size(),728);
  for(int i=0;i<4;i++){
   eq(s.plan.price[i],100+d*(i+1)*10);eq(s.plan.fraction[i],.25);
   run(trade,s.plan.price[i]);s=load();eq(volume,3-i);eq(s.plan.closed[i],.25);
   CHECK(!s.plan.giveback.armed && s.plan.giveback.profitBooked);
  }
  eq(s.plan.realizedR,2.5);eq(sends,4);
  // Fourth target must never be misclassified as the old half-exit action 3.
  s=setup(buy,5,5);for(int i=1;i<=3;i++)run(trade,100+d*10*i);
  mode=2;run(trade,100+d*40);eq(load().pendingStage,3);eq(sends,4);
  run(trade,100+d*40);eq(sends,4);
  volume-=pending.volume;mode=0;run(trade,100+d*40);
  s=load();eq(s.plan.remaining,.2);eq(s.plan.closed[3],.2);eq(s.plan.structureClosed[0],0);eq(sends,4);
  run(trade,100+d*50);eq(volume,0);eq(sends,5);
  // Broker rejection retries only the unfinished stage, after the retry window.
  s=setup(buy,4);mode=1;run(trade,100+d*10);eq(volume,4);eq(sends,1);
  mode=0;run(trade,100+d*10);eq(sends,1);clockNow+=6;
  run(trade,100+d*10);eq(volume,3);eq(sends,2);eq(load().plan.closed[0],.25);
  // Fractional fallback and lot-step residue: original .04 => .01/.01/.02.
  s=setup(buy,2.5,.04);eq(s.plan.count,3);
  eq(s.plan.fraction[0],.25);eq(s.plan.fraction[1],.25);eq(s.plan.fraction[2],.5);
  for(double r:{1.,2.,2.5})run(trade,100+d*10*r);
  eq(volume,0);eq(load().plan.realizedR,2);
  // No legal .01 partial fits a .04 position split five ways: final gets residue.
  s=setup(buy,5,.04);for(int i=0;i<4;i++)eq(s.plan.fraction[i],0);
  eq(s.plan.fraction[4],1);run(trade,100+d*10);eq(sends,0);
  run(trade,100+d*50);eq(volume,0);eq(sends,1);
  // Single fractional final target is persistable; RR=1 preserves old allocation.
  s=setup(buy,.5);eq(load().plan.count,1);run(trade,100+d*5);eq(volume,0);
  s=setup(buy,1);eq(s.plan.count,2);eq(s.plan.fraction[0],.75);eq(s.plan.price[1],100+d*20);
  // Quote gap fills each target at the current executable quote once.
  setup(buy,4);run(trade,100+d*50);eq(volume,0);eq(sends,4);eq(load().plan.realizedR,5);
 }
 // Genuine v9 layout with all old pending-action codes, including vicinity and giveback.
 for(int old:{-1,0,1,2,3,4,5,6,7,8,9,10}){
  auto s=setup(true,4);CHECK(CMarcoStagedTP::Build(s.plan,true,100,90,120,130,1,0,0,.01,2));
  s.pendingStage=old;CHECK(CMarcoLiveStagedTP::Save(magic,identifier,s));
  auto &bytes=files[CMarcoLiveStagedTP::Path(magic,identifier)];eq(bytes.size(),676);
  int32_t v9=9;std::memcpy(bytes.data(),&v9,4);auto upgraded=load();
  int expected=old;
  if(old>=3&&old<=6)expected=MARCO_TP_HALF+old-3;
  if(old>=7&&old<=9)expected=MARCO_TP_VICINITY+old-7;
  if(old==10)expected=MARCO_TP_GIVEBACK;
  eq(upgraded.pendingStage,expected);eq(upgraded.plan.count,3);eq(upgraded.plan.fraction[0],.5);
  int32_t version;std::memcpy(&version,files[CMarcoLiveStagedTP::Path(magic,identifier)].data(),4);eq(version,10);
 }
 // Reject invalid counts before attempting to read stage records.
 for(int count:{0,257}){
  setup(true,4);auto &bytes=files[CMarcoLiveStagedTP::Path(magic,identifier)];int32_t value=count;
  std::memcpy(bytes.data()+4,&value,4);SMarcoLiveTPState bad;CHECK(!CMarcoLiveStagedTP::Load(magic,identifier,bad));
 }
 std::cout<<checks<<" live RR ladder, lot grid, restart and legacy migration checks passed\n";
}
