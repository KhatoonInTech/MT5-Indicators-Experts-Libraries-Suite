"""Production opposing-event sequence and durable live manager with a fake broker."""
from pathlib import Path
import re, subprocess
root=Path(__file__).resolve().parents[2]
parts=[(root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text()]
parts[0]=parts[0].replace('int PeriodSeconds(int){return 60;}','int PeriodSeconds(int tf){return tf*60;}')
parts.append(r'''
using uint=unsigned int;
enum {PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M3=3,TIME_DATE=1,TIME_SECONDS=2};
template<class T> int ArraySize(const std::vector<T>&v){return (int)v.size();}
template<class T> void ArrayResize(std::vector<T>&v,int n){v.resize(n);}
string EnumToString(int x){return std::to_string(x);}
string TimeToString(datetime x,int){return std::to_string(x);}
template<class...T>void Print(T...){}
''')
for name in ('trade_rejection.mqh','staged_tp.mqh','opposing_sequence.mqh','opposing_entry_wait.mqh','staged_tp_live.mqh'):
    source=(root/'Include/Custom/Marcotrades'/name).read_text(encoding='utf-8-sig')
    source=re.sub(r'^#include.*$','',source,flags=re.M)
    source=re.sub(r'\blong\b','long long',source)
    source=re.sub(r'\b(\w+)\s+(\w+)\[\];',r'std::vector<\1> \2;',source)
    parts.append(source)
parts.append(r'''
enum {ENTRY_TF_M1=1, ENTRY_TF_LB=0}; struct EntryContext { CTradeRejectionHistory rawExitHistory; };
template<class T>T* GetPointer(T &v){return &v;}
struct ZigZag;
struct CMarcoMomentumContext {int tf=2; CTradeRejectionHistory history; ZigZag *zz=nullptr;};
struct CMarcoMomentumContexts {
 std::vector<CMarcoMomentumContext*> v;bool available=true;
 int Count(){return v.size();} CMarcoMomentumContext* At(int i){return v.at(i);}
 CMarcoMomentumContext* Find(int tf){for(auto c:v)if(c->tf==tf)return c;return nullptr;}
 bool Advance(datetime){return available;}
};
''')
for name,cls in [('marco_live_auto.mqh','LiveObserver'),('marco_backtest.mqh','BacktestObserver')]:
    source=(root/'Include/Custom/Marcotrades'/name).read_text(encoding='utf-8-sig')
    methods=[]
    for signature in ('   CTradeRejectionHistory *MomentumHistory(', '   bool FailedMomentumEntry(', '   CTradeRejectionHistory *OpposingExitHistory(', '   SMarcoSequenceSignal ObserveOpposingSequence('):
        start=source.index(signature)
        body=source.index('{',start);end=body+1;depth=1
        while depth:
            depth+=(source[end]=='{')-(source[end]=='}');end+=1
        method=source[start:end].replace('m1LBContext.','m1LBContext->').replace('context.history','context->history').replace('context.tf','context->tf')
        method=method.replace('::FailedEntry(history,','::FailedEntry(*history,')
        method=method.replace('::PreEntryContinuation(history,','::PreEntryContinuation(*history,').replace('::Advance(history,','::Advance(*history,')
        methods.append(method)
    parts.append('class '+cls+' { public: int m_entryTF=ENTRY_TF_M1,m_tradeTF=PERIOD_M3; int EntryFrame(){return m_entryTF==ENTRY_TF_LB ? m_tradeTF : m_entryTF;} EntryContext *m1LBContext=nullptr; CTradeRejectionHistory m_htfRawExit; CMarcoMomentumContexts m_momentumContexts;\n'+'\n'.join(methods)+'\n};')
parts.append(r'''
int checks=0;
void check(bool v){++checks;if(!v){std::cerr<<"Failed check "<<checks<<"\n";abort();}}
void eqAt(double a,double b,int line){if(std::abs(a-b)>=1e-8)std::cerr<<"line="<<line<<" actual="<<a<<" expected="<<b<<"\n";check(std::abs(a-b)<1e-8);}
#define eq(a,b) eqAt(a,b,__LINE__)
SMarcoTPPlan plan(int d){SMarcoTPPlan p;check(CMarcoStagedTP::Build(p,d==1,100,100-d*10,100+d*20,100+d*30,1,2,0,.01,2));return p;}
void event(CTradeRejectionHistory &h,int d,int t,string name=""){
 if(name=="") name=d==1?"BR-CHoCH":"BL-CHoCH";
 h.Observe(name,t,t+60,t==200?150:t-20,105,105);
}
void source(CTradeRejectionHistory &h,int d,int available=260){
 h.BeginZones();h.Zone("raw-opposing",d==-1,104,106,150,0,200,available);h.EndZones(available);
}
SMarcoSequenceSignal advance(CTradeRejectionHistory &h,SMarcoTPPlan &p,double price,int now,int slot=0,int tf=3){
 return CMarcoOpposingSequence::Advance(h,p.sequence,slot,tf,p.direction,p.entry,price,100,now);
}
void fill(SMarcoTPPlan &p,double price,int now){
 double lots=p.sequence.share>=1?4*p.remaining:CMarcoStagedTP::PartialLots(4*p.remaining,p.sequence.share,.01,.01);
 p.sequence.requestedLots=lots;CMarcoStagedTP::SequenceFill(p,lots,price,now,4,.01,.01);
}
void reset(int d){files.clear();handles.clear();volume=4;sl=100-d*10;tp=100+d*30;bid=ask=100;step=.01;sends=mode=0;modifyAllowed=enabled=true;clockNow=1000;}
SMarcoLiveTPState load(){SMarcoLiveTPState s;check(CMarcoLiveStagedTP::Load(magic,identifier,s));return s;}
void save(SMarcoTPPlan p){SMarcoLiveTPState s{};s.plan=p;s.lots=4;s.riskCash=40;s.pendingStage=-1;check(CMarcoLiveStagedTP::Save(magic,identifier,s));}
void preentry(CTradeRejectionHistory &h,int d,string kind,bool sweep=false,int available=60){
 h.Observe(sweep?(d==1?"SSL-Swept":"BSL-Swept"):(d==1?"BR-CHoCH":"BL-CHoCH"),40,available,20,105,105);
 h.BeginZones();h.Zone(kind,d==-1,104,106,20,0,40,available);h.EndZones(available);
}
void continuation(CTradeRejectionHistory &h,int d,int time=120,int available=180){
 // This BOS no longer originates within the LB: it must inherit the first link.
 h.Observe(d==1?"BR-BOS":"BL-BOS",time,available,time-10,95,95);
}
void preentryTests(){
 for(int d:{-1,1})for(int tf:{1,3})for(bool swept:{false,true}){
  string kind=d==1?(swept?"BR-LB-SSL":"BR-LB-IND"):(swept?"BL-LB-BSL":"BL-LB-IND");
  int slot=tf==1?1:0;
  // IND and sweep sources both support CHoCH -> entry -> adjacent BOS.
  for(bool sweepLabel:{false,true}){
   auto p=plan(d);CTradeRejectionHistory h;preentry(h,d,kind,sweepLabel);
   eq(advance(h,p,100-d*2,100,slot,tf).action,0);eq(p.sequence.step,0);
   continuation(h,d);eq(advance(h,p,100-d*2,179,slot,tf).action,0);
   auto a=advance(h,p,100-d*2,180,slot,tf);
   eq(a.action,2);eq(a.step,2);eq(a.share,1);eq(a.tf,tf);check(a.lbId==kind);
   eq(p.sequence.firstEvent,40);eq(p.sequence.closed[0],0);check(!p.breakeven);
   fill(p,100-d*2,180);eq(p.remaining,0);eq(p.sequence.closed[1],1);
   eq(advance(h,p,100-d*2,190,slot,tf).action,0);
  }
  // An event's closed-bar availability, not its candle's open, is decisive.
  auto p=plan(d);CTradeRejectionHistory h;preentry(h,d,kind);continuation(h,d,80,140);
  eq(advance(h,p,100-d*2,140,slot,tf).action,2);
  // TP or exact entry price cannot trigger the new losing-price full exit.
  for(double price:{100.0,100.0+d*2}){
   p=plan(d);h.Reset();preentry(h,d,kind);continuation(h,d);
   eq(advance(h,p,price,180,slot,tf).action,0);
   eq(advance(h,p,100-d*2,190,slot,tf).action,0); // No delayed reuse of a consumed BOS.
  }
  // There is no close just because the pre-entry structure exists.
  p=plan(d);h.Reset();preentry(h,d,kind);
  eq(advance(h,p,100-d*2,500,slot,tf).action,0);
  // A newer structure already known at entry interrupts the seed.
  h.Observe(d==1?"BL-BOS":"BR-BOS",70,90,65,95,95);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // An intervening post-entry direction change also breaks adjacency.
  p=plan(d);h.Reset();preentry(h,d,kind);
  h.Observe(d==1?"BL-BOS":"BR-BOS",110,150,105,95,95);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // A revision of the first event to the opposite direction cancels the link.
  p=plan(d);h.Reset();preentry(h,d,kind);
  h.Observe(d==1?"BSL-Swept":"SSL-Swept",40,160,20,105,105);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // Neither a later LB nor a later relabel may retrofit a pre-entry first event.
  p=plan(d);h.Reset();preentry(h,d,kind);h.Reset();
  h.Observe(d==1?"BR-CHoCH":"BL-CHoCH",40,60,20,105,105);
  h.BeginZones();h.Zone(kind,d==-1,104,106,20,0,40,130);h.EndZones(130);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  p=plan(d);h.Reset();preentry(h,-d,kind);
  h.Observe(d==1?"BR-CHoCH":"BL-CHoCH",40,130,20,105,105);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // An unlinked latest opposing event cannot borrow an older LB's link.
  p=plan(d);h.Reset();preentry(h,d,kind);continuation(h,d,70,90);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // Histories from different TFs must never form a pair together.
  p=plan(d);h.Reset();preentry(h,d,kind);CTradeRejectionHistory other;continuation(other,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  eq(advance(other,p,100-d*2,180,1-slot,tf==1?3:1).action,0);
  // Existing/recovered cursors must not replay an event already consumed.
  p=plan(d);h.Reset();preentry(h,d,kind);continuation(h,d);p.sequence.seen[slot]=120;
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // Durable live close of the actual remainder, retry after rejection/reload.
  reset(d);p=plan(d);p.remaining=.75;volume=3;h.Reset();preentry(h,d,kind);continuation(h,d);
  save(p);auto restored=load();advance(h,restored.plan,100-d*2,180,slot,tf);save(restored.plan);
  CTrade trade;bid=ask=100-d*2;mode=1;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
  eq(volume,3);eq(load().plan.sequence.requestedLots,3);check(load().plan.sequence.pending);
  mode=0;clockNow+=6;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
  eq(volume,0);eq(load().plan.sequence.closed[0],0);eq(load().plan.sequence.closed[1],.75);
  eq(load().plan.sequence.firstEvent,40);eq(sends,2);
 }
}
template<class Observer>void observerTests(){
 // Failed-entry tracking follows the selected intermediate TF, not setup/M1.
 for(int d:{-1,1}){
  Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;
  CMarcoMomentumContext middle;middle.tf=3;o.m_momentumContexts.v.push_back(&middle);
  middle.history.Observe(d==1?"BL-CHoCH":"BR-CHoCH",120,180,100,105,110);
  middle.history.Observe(d==1?"SSL-Swept":"BSL-Swept",120,360,100,105,110);
  middle.history.Observe(d==1?"BR-BOS":"BL-BOS",300,360,280,105,110);
  auto p=plan(d);p.reversalEntryEvent=120;p.reversalEntryTF=3;
  auto a=o.ObserveOpposingSequence(p,240,359,100-d*2);eq(a.action,0);
  a=o.ObserveOpposingSequence(p,240,360,100-d*2);eq(a.action,2);eq(a.tf,3);eq(a.share,1);
  check(p.reversalEntryDone);
  p=plan(d);p.reversalEntryEvent=120;p.reversalEntryTF=1;
  eq(o.ObserveOpposingSequence(p,240,360,100-d*2).action,0);
 }
 for(int d:{-1,1})for(bool onM1:{false,true})for(int mode:{ENTRY_TF_M1}){
  Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_entryTF=mode;
  auto &full=onM1?m1.rawExitHistory:o.m_htfRawExit;
  auto &partial=onM1?o.m_htfRawExit:m1.rawExitHistory;
  preentry(full,d,"pre-entry-LB");continuation(full,d,300,360);
  // The other TF has an ordinary first linked structure in the same cycle.
  event(partial,d,200);source(partial,d);
  auto p=plan(d);auto a=o.ObserveOpposingSequence(p,100,360,100-d*2);
  eq(a.action,2);eq(a.share,1);eq(a.tf,onM1?1:3);eq(p.sequence.closed[0],0);
  // Profit-side execution retains the normal partial policy on the other TF.
  p=plan(d);a=o.ObserveOpposingSequence(p,100,360,100+d*2);
  eq(a.action,1);eq(a.share,.25);eq(a.tf,onM1?3:1);
 }
 // LB-TF mode now has one endpoint. A separately seeded old M1 context cannot close it.
 for(int d:{-1,1}){
  Observer same;EntryContext extra;same.m_entryTF=ENTRY_TF_LB;same.m_tradeTF=3;same.m1LBContext=&extra;
  event(extra.rawExitHistory,d,200);source(extra.rawExitHistory,d);
  auto only=plan(d);eq(same.ObserveOpposingSequence(only,100,260,100+d*2).action,0);
  event(same.m_htfRawExit,d,300);source(same.m_htfRawExit,d);
  auto signal=same.ObserveOpposingSequence(only,100,360,100+d*2);eq(signal.action,1);eq(signal.tf,3);
 }
 // A setup on M1 is observed once, not paired with a duplicate M1 context.
 Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=PERIOD_M1;
 preentry(o.m_htfRawExit,1,"M1-LB");continuation(o.m_htfRawExit,1);
 auto p=plan(1);eq(o.ObserveOpposingSequence(p,100,180,98).action,2);
 eq(o.ObserveOpposingSequence(p,100,181,98).action,0);
}

template<class Observer>void multiTFTests(){
 for(int d:{-1,1})for(int mode:{ENTRY_TF_M1}){
  // Both endpoint priorities are retained; intermediate priorities descend.
  for(int candidate:{1,5,4,3,2}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c2,c3,c4;c2.tf=2;c3.tf=3;c4.tf=4;
   o.m_momentumContexts.v={&c2,&c3,&c4};
   event(c2.history,d,200);source(c2.history,d);
   if(candidate!=2){event(c3.history,d,200);source(c3.history,d);}
   if(candidate==4||candidate==5||candidate==1){event(c4.history,d,200);source(c4.history,d);}
   if(candidate==5||candidate==1){event(o.m_htfRawExit,d,200);source(o.m_htfRawExit,d);}
   if(candidate==1){event(m1.rawExitHistory,d,200);source(m1.rawExitHistory,d);}
   auto p=plan(d);eq(o.ObserveOpposingSequence(p,100,259,100+d*2).action,0);
   auto a=o.ObserveOpposingSequence(p,100,260,100+d*2);
   eq(a.action,1);eq(a.share,.25);eq(a.tf,candidate==1?(mode==ENTRY_TF_M1?1:5):candidate);
   eq(o.ObserveOpposingSequence(p,100,260,100+d*2).action,0); // Pending: no duplicate.
  }
  // Every intermediate can own the sequence, with no takeover by another TF.
  for(int selected:{2,3,4})for(bool firstProfit:{false,true})for(bool secondProfit:{false,true}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c2,c3,c4;c2.tf=2;c3.tf=3;c4.tf=4;o.m_momentumContexts.v={&c2,&c3,&c4};
   auto &h=o.m_momentumContexts.Find(selected)->history;event(h,d,200);source(h,d);
   auto p=plan(d);auto a=o.ObserveOpposingSequence(p,100,260,100+d*(firstProfit?2:-2));
   eq(a.tf,selected);eq(a.share,firstProfit?.25:.5);eq(p.sequence.seen[selected],200);
   fill(p,100+d*(firstProfit?2:-2),260);
   // Higher/lower/endpoint events cannot become a second exit or new first exit.
   for(auto c:o.m_momentumContexts.v)if(c->tf!=selected){event(c->history,d,300);source(c->history,d,360);}
   event(m1.rawExitHistory,d,300);source(m1.rawExitHistory,d,360);
   event(o.m_htfRawExit,d,300);source(o.m_htfRawExit,d,360);
   eq(o.ObserveOpposingSequence(p,100,360,100-d*2).action,0);eq(p.sequence.step,1);
   // Save/reload retains the selected TF, its cursor, and original first-profit flag.
   save(p);p=load().plan;eq(p.sequence.tf,selected);eq(p.sequence.seen[selected],200);
   continuation(h,d,400,460);
   a=o.ObserveOpposingSequence(p,100,460,100+d*(secondProfit?3:-3));
   eq(a.tf,selected);eq(a.share,secondProfit?(firstProfit?.25:0):1);eq(p.sequence.step,2);
   if(a.share>0)fill(p,100+d*(secondProfit?3:-3),460);
   eq(p.remaining,secondProfit?(firstProfit?.5625:.5):0);
   eq(o.ObserveOpposingSequence(p,100,500,100-d*2).action,0);
  }
  // Cancel on an adjacent pro-position event or a revision of the first event.
  for(bool revision:{false,true}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c;c.tf=4;o.m_momentumContexts.v={&c};
   event(c.history,d,200);source(c.history,d);auto p=plan(d);
   o.ObserveOpposingSequence(p,100,260,100+d*2);fill(p,100+d*2,260);
   if(revision){c.history.Observe(d==1?"BSL-Swept":"SSL-Swept",200,360,150,105,105);continuation(c.history,d,300,360);}
   else event(c.history,d,300,d==1?"BL-BOS":"BR-BOS");
   event(o.m_htfRawExit,d,300);source(o.m_htfRawExit,d,360);
   eq(o.ObserveOpposingSequence(p,100,360,100-d*2).action,0);eq(p.sequence.step,2);
   eq(o.ObserveOpposingSequence(p,100,500,100-d*2).action,0);
  }
  // An intermediate full pre-entry continuation takes precedence over endpoint partials.
  for(int selected:{2,3,4}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c;c.tf=selected;o.m_momentumContexts.v={&c};
   preentry(c.history,d,"intermediate-raw-LB");continuation(c.history,d,300,360);
   event(m1.rawExitHistory,d,200);source(m1.rawExitHistory,d);
   event(o.m_htfRawExit,d,200);source(o.m_htfRawExit,d);
   auto p=plan(d);auto a=o.ObserveOpposingSequence(p,100,360,100-d*2);
   eq(a.action,2);eq(a.tf,selected);eq(a.share,1);eq(p.sequence.closed[0],0);
  }
  // No cross-TF borrowing of an LB or pre-entry event.
  Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;
  CMarcoMomentumContext c2,c3;c2.tf=2;c3.tf=3;o.m_momentumContexts.v={&c2,&c3};
  source(c2.history,d);event(c3.history,d,200);auto p=plan(d);
  eq(o.ObserveOpposingSequence(p,100,260,100-d*2).action,0);
 }
 // All 19 intermediate slots persist, including the largest supported index.
 reset(1);auto p=plan(1);
 for(int i=0;i<MARCO_OPPOSING_TF_SLOTS;i++)p.sequence.seen[i]=100+i;
 save(p);auto restored=load();
 for(int i=0;i<MARCO_OPPOSING_TF_SLOTS;i++)eq(restored.plan.sequence.seen[i],100+i);
 // Upgrade an active v7 pending sequence without losing its lock or replaying intermediates.
 p.sequence.step=1;p.sequence.tf=3;p.sequence.firstEvent=200;p.sequence.firstProfit=true;
 p.sequence.pending=true;p.sequence.share=.25;p.sequence.requestedLots=1;save(p);
 auto &old=files[CMarcoLiveStagedTP::Path(magic,identifier)];old.resize(452);
 int32_t v7=7;std::memcpy(old.data(),&v7,4);restored=load();
 eq(restored.plan.sequence.seen[0],100);eq(restored.plan.sequence.seen[1],101);
 eq(restored.plan.sequence.tf,3);eq(restored.plan.sequence.step,1);check(restored.plan.sequence.pending);
 eq(restored.plan.sequence.requestedLots,1);eq(restored.plan.sequence.firstEvent,200);
 for(int i=2;i<MARCO_OPPOSING_TF_SLOTS;i++)eq(restored.plan.sequence.seen[i],1000);
 clockNow=2000;restored=load();eq(restored.plan.sequence.seen[20],1000);
 // Truncated v8 cannot be accepted as a valid durable state.
 files[CMarcoLiveStagedTP::Path(magic,identifier)].pop_back();
 check(!CMarcoLiveStagedTP::Load(magic,identifier,restored));
}

void nonoverlapExitTests(){
 for(int d:{-1,1})for(int tf:{1,2,3,4,5}){
  auto p=plan(d);CTradeRejectionHistory h;event(h,d,200);source(h,d);
  eq(advance(h,p,100-d*2,260,0,tf).action,1);fill(p,100-d*2,260);
  string opp=d==1?"BR-BOS":"BL-BOS";
  h.Observe(opp,300,360,250,105,105);
  eq(advance(h,p,100-d*2,360,0,tf).action,0);eq(p.sequence.step,1);
  h.Observe(opp,400,460,260,105,105);
  eq(advance(h,p,100-d*2,460,0,tf).action,2);eq(p.sequence.step,2);
  // An overlapping first post-entry continuation must also wait for a new pivot.
  p=plan(d);h.Reset();preentry(h,d,"pre-entry-LB");
  h.Observe(opp,120,180,50,95,95);eq(advance(h,p,100-d*2,180,0,tf).action,0);
  h.Observe(opp,240,300,60,95,95);eq(advance(h,p,100-d*2,300,0,tf).action,2);
  // A direction interruption while waiting still cancels the outstanding second exit.
  p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260,0,tf);fill(p,100-d*2,260);
  h.Observe(opp,300,360,250,105,105);advance(h,p,100-d*2,360,0,tf);
  h.Observe(d==1?"BL-BOS":"BR-BOS",400,460,250,105,105);
  eq(advance(h,p,100-d*2,460,0,tf).action,0);eq(p.sequence.step,2);
 }
}

int main(){
 nonoverlapExitTests();
 preentryTests();
 multiTFTests<LiveObserver>();multiTFTests<BacktestObserver>();
 observerTests<LiveObserver>();observerTests<BacktestObserver>();
 for(int d:{-1,1}){
  for(bool firstProfit:{false,true})for(bool secondProfit:{false,true}){
   auto p=plan(d);CTradeRejectionHistory h;event(h,d,200);source(h,d);
   auto a=advance(h,p,100+d*(firstProfit?2:-2),259);eq(a.action,0);
   a=advance(h,p,100+d*(firstProfit?2:-2),260);eq(a.action,1);eq(a.share,firstProfit?.25:.5);
   eq(advance(h,p,100,260).action,0); // Pending requests cannot repeat.
   fill(p,100+d*(firstProfit?2:-2),260);eq(p.remaining,firstProfit?.75:.5);check(p.breakeven==firstProfit);
   eq(p.structureClosed[0],0);eq(p.sequence.closed[0],firstProfit?.25:.5);
   eq(advance(h,p,100,270).action,0); // Same event cannot become second.
   event(h,d,300,d==1?"BR-BOS":"BL-BOS");
   a=advance(h,p,100+d*(secondProfit?3:-3),360);
   double share=secondProfit?(firstProfit?.25:0):1;
   eq(a.share,share);eq(a.step,2);
   if(share>0)fill(p,100+d*(secondProfit?3:-3),360);
   eq(p.remaining,secondProfit?(firstProfit?.5625:.5):0);
   event(h,d,400,d==1?"BR-BOS":"BL-BOS");eq(advance(h,p,100,460).action,0);
  }
  auto p=plan(d);CTradeRejectionHistory h;event(h,d,200); // Unlinked structure never starts.
  eq(advance(h,p,100,260).action,0);source(h,d,300);
  eq(advance(h,p,100,300).action,0); // Later LB cannot retrofit the already observed event.
  p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260);fill(p,100-d*2,260);
  event(h,d,300,d==1?"BL-BOS":"BR-BOS");eq(advance(h,p,100,360).action,0);eq(p.sequence.step,2);
  // Cross-TF event cannot be the second event of an already selected sequence.
  p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260);fill(p,100-d*2,260);
  event(h,d,300,d==1?"BR-BOS":"BL-BOS");eq(advance(h,p,100,360,1,1).action,0);eq(p.sequence.step,1);
  // A reclassification invalidating the first event cancels the second close.
  h.Observe(d==1?"BSL-Swept":"SSL-Swept",200,360,150,105,105);
  eq(advance(h,p,100,360).action,0);eq(p.sequence.step,2);
  // Live close request, persistence, BE only on profitable partials, and no resend.
  for(bool profit:{false,true}){
   reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);
   advance(h,p,100+d*(profit?2:-2),260);save(p);CTrade trade;bid=ask=100+d*(profit?2:-2);
   check(CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1));
   eq(volume,profit?3:2);eq(sl,profit?100:100-d*10);
   auto st=load();eq(st.plan.sequence.step,1);check(!st.plan.sequence.pending);eq(st.plan.sequence.time[0],1000);
   eq(st.plan.sequence.closed[0],profit?.25:.5);eq(st.plan.structureClosed[0],0);
   CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(sends,1);
  }
  // Second live step uses the saved remainder and survives a reload between steps.
  for(bool firstProfit:{false,true})for(bool secondProfit:{false,true}){
   reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);
   advance(h,p,100+d*(firstProfit?2:-2),260);save(p);CTrade trade;
   bid=ask=100+d*(firstProfit?2:-2);CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
   auto st=load();event(h,d,300,d==1?"BR-BOS":"BL-BOS");
   advance(h,st.plan,100+d*(secondProfit?3:-3),360);check(CMarcoLiveStagedTP::Save(magic,identifier,st));
   bid=ask=100+d*(secondProfit?3:-3);clockNow+=60;
   CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
   eq(volume,secondProfit?(firstProfit?2.25:2):0);
   st=load();eq(st.plan.sequence.step,2);
   if(firstProfit && secondProfit)eq(st.plan.sequence.closed[1],.1875);
   if(!firstProfit && !secondProfit)eq(st.plan.sequence.closed[1],.5);
   if(!firstProfit && secondProfit){eq(st.plan.sequence.closed[1],0);eq(sends,1);eq(sl,100-d*10);}
  }
  // A rejected request retries the same intended amount, not another 25%.
  reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100+d*2,260);save(p);
  CTrade trade;bid=ask=100+d*2;mode=1;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(volume,4);eq(load().plan.sequence.requestedLots,1);
  mode=0;clockNow+=6;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(volume,3);eq(sends,2);
  // A timeout keeps the sequence pending until a real volume reduction is observed.
  reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260);save(p);bid=ask=100-d*2;mode=2;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(sends,1);eq(volume,4);
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(sends,1);
  volume-=pending.volume;mode=0;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
  eq(load().plan.sequence.closed[0],.5);eq(volume,2);eq(sends,1);
  // Upgrade v3 once; later loads must not move the observation cursor forward.
  reset(d);save(plan(d));auto &old=files[CMarcoLiveStagedTP::Path(magic,identifier)];old.resize(332);
  int32_t v3=3;std::memcpy(old.data(),&v3,4);auto migrated=load();
  eq(migrated.plan.sequence.seen[0],1000);eq(files[CMarcoLiveStagedTP::Path(magic,identifier)].size(),676);
  clockNow=2000;eq(load().plan.sequence.seen[0],1000);
 }
 std::cout<<checks<<" opposing-sequence assertions passed\n";
}
''')
out=root/'Tests/Marcotrades/_review';out.mkdir(exist_ok=True)
cpp=out/'opposing_sequence.cpp';exe=out/'opposing_sequence.exe'
cpp.write_text('\n'.join(parts),encoding='utf-8')
subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
subprocess.run([str(exe)],check=True)
