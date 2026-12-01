#ifndef GOLD_DEVANCI_EXITS_MQH
#define GOLD_DEVANCI_EXITS_MQH
#include <Custom\Marcotrades\staged_tp.mqh>

enum ENUM_GOLD_ONE_R_DROP
  {
   GOLD_ONE_R_CLOSE_HALF=0, // Close 50% of open position
   GOLD_ONE_R_BREAKEVEN=1, // Bring SL to breakeven
   GOLD_ONE_R_BOTH=2       // Both
  };

struct SGoldProfitFallback
  {
   double peakR;
   datetime seenEvent;
   int consecutiveOpposing;
   bool halfTaken,awaitingAdjacent,disabled;
  };

struct SGoldIndExit
  {
   string zoneId;
   datetime mitigation,available,seenEvent;
   int count;
   datetime firstOpposing;
   double protectedReference;
   bool active,fullExit;
  };

struct SGoldSweepSignal
  {
   datetime time,available,pivotTime;
   double pivotPrice;
   int direction;
   double sweepPrice; // Frozen horizontal sweep level, distinct from its protected SL pivot.
   datetime legStart; // Earliest connected same-direction sweep; retain its guard/SL history.
   bool singleStructure; // Frozen pre-sweep run permits the first confirming structure.
  };
struct SGoldSweepConfirmation
  {
   SGoldSweepSignal signal;
   datetime seenEvent;
   int count;
   bool active;
  };
// Only rejected-sweep history is shared. Pending actions stay separate.
struct SGoldSweepRejection
  {
   SGoldSweepSignal signal;
   datetime rejectedAt;
  };
struct SGoldSweepRepeat
  {
   SGoldSweepSignal blockedBuy,blockedSell,pending,result;
   datetime seen,confirmingEvent;
   bool waiting,held,released;
  };

class CGoldRepeatedSweep
  {
public:
   static void Block(SGoldSweepRepeat &state,const SGoldSweepSignal &signal)
     {
      if(signal.time<=0 || signal.available<=0) return;
      if(signal.direction==1 && signal.available>=state.blockedBuy.available) state.blockedBuy=signal;
      if(signal.direction==-1 && signal.available>=state.blockedSell.available) state.blockedSell=signal;
     }
   static void Step(SGoldSweepRepeat &state,const SGoldSweepSignal &fresh,
                    datetime now,datetime eventTime,int direction,bool requireWait,
                    bool stillValid,bool replaces,datetime pivotTime,double pivotPrice)
     {
      if(now<=0 || state.seen==now) return;
      state.seen=now; state.held=false; state.released=false;
      ZeroMemory(state.result);
      if(state.waiting)
        {
         if(state.pending.available<now-now%86400) state.waiting=false;
         else if(now>state.pending.available && eventTime>state.confirmingEvent &&
                 eventTime<now && (direction==1 || direction==-1))
           {
            state.waiting=false;
            if(direction==state.pending.direction && stillValid)
              { state.result=state.pending; state.released=true; return; }
            if(direction==-state.pending.direction && fresh.available==now &&
               fresh.direction==direction && replaces)
              {
               state.result=fresh;
               state.result.pivotTime=pivotTime; state.result.pivotPrice=pivotPrice;
               state.released=true; return;
              }
            // Opposite structure without a confirmed conversion cancels the wait.
           }
         else { state.held=true; return; }
        }
      if(fresh.time<=0 || fresh.available!=now) return;
      if(!requireWait) { state.result=fresh; return; }
      state.pending=fresh;
      // The second sweep's own protected pivot, not the inherited first-sweep SL.
      state.pending.pivotTime=pivotTime; state.pending.pivotPrice=pivotPrice;
      state.confirmingEvent=MathMax(eventTime,fresh.time);
      state.waiting=true; state.held=true;
     }
  };
struct SGoldSweepExit
  {
   datetime available,seenEvent;
   int direction,count;
   bool active;
   datetime sweepTime;
   datetime legStart;
   bool halfTaken;
   datetime paidSweep;
   bool singleStructure;
  };

// Gold-only exits. The plan contains completed fills, never pending full TPs.
class CGoldDeVanciExits
  {
private:
   static ENUM_GOLD_ONE_R_DROP s_oneRDrop;
public:
   static void ConfigureOneRDrop(ENUM_GOLD_ONE_R_DROP mode) { s_oneRDrop=mode; }
   // Count only new, confirmed BOS/CHoCH events. The structure which prints
   // the sweep is number one; a supporting structure cancels this sequence.
   static bool SweepExit(SMarcoTPPlan &plan,SGoldSweepExit &state,datetime opened,
                         const SGoldSweepSignal &sweep,datetime eventTime,int eventDirection,
                         datetime knownAt,datetime filledAt,double structureClose,double fill,
                         double originalLots,double step,double minimum)
     {
      if(plan.remaining<=1e-9 || opened>=knownAt) return false;
      if(sweep.available==knownAt && sweep.available>state.available && sweep.direction==-plan.direction &&
         sweep.time>state.paidSweep)
        {
         state.available=sweep.available; state.direction=sweep.direction;
         state.sweepTime=sweep.time;
         state.legStart=sweep.legStart;
         state.singleStructure=sweep.singleStructure;
         state.active=true; state.count=0; state.seenEvent=0;
        }
      if(!state.active || eventTime<=0 || eventTime<=state.seenEvent || eventTime>=knownAt ||
         (eventDirection!=1 && eventDirection!=-1)) return false;
      state.seenEvent=eventTime;
      if(eventDirection!=state.direction) { state.active=false; state.count=0; return false; }
      if(++state.count<(state.singleStructure ? 1 : 2)) return false;
      state.active=false;
      if(filledAt<knownAt || plan.direction*(structureClose-plan.entry)<=0 ||
         plan.direction*(fill-plan.entry)<=0 || plan.direction*(fill-CMarcoStagedTP::Stop(plan))<=0) return false;
      double fraction=plan.remaining;
      if(!state.halfTaken)
        {
         if(originalLots<=0 || step<=0 || minimum<=0) return false;
         double lots=MathFloor(originalLots*plan.remaining/(2.0*step)+1e-8)*step;
         if(lots<minimum-1e-9 || lots<=0 || originalLots*plan.remaining-lots<minimum-1e-9) return false;
         fraction=lots/originalLots;
        }
      Fill(plan,fraction,fill,filledAt,false,4);
      if(!state.halfTaken) CMarcoStagedTP::TightenStop(plan,plan.entry);
      state.halfTaken=true; state.paidSweep=state.sweepTime;
      return true;
     }

   static bool Build(SMarcoTPPlan &plan,bool buy,double entry,double sl)
     {
      ZeroMemory(plan);
      plan.direction=buy ? 1 : -1;
      plan.entry=entry; plan.initialSL=sl; plan.remaining=1;
      plan.giveback.done=true;
      return MathIsValidNumber(entry) && MathIsValidNumber(sl) && entry>0 && sl>0 &&
             plan.direction*(entry-sl)>0;
     }

   static bool IndExitConfirmed(const SMarcoTPPlan &plan,SGoldIndExit &state,
                                datetime eventTime,int direction,datetime knownAt,
                                double structureClose,double fill,double protectedPrice)
     {
      if(!state.active || knownAt<state.available || eventTime<=state.mitigation ||
         eventTime<=state.seenEvent || eventTime>=knownAt || (direction!=1 && direction!=-1)) return false;
      state.seenEvent=eventTime;
      if(direction==plan.direction) { state.count=0; state.firstOpposing=0; state.protectedReference=0; return false; }
      if(state.firstOpposing==0)
        {
         state.firstOpposing=eventTime;
         state.protectedReference=MathIsValidNumber(protectedPrice) && protectedPrice>0 ? protectedPrice : 0;
        }
      state.count++;
      double risk=MathAbs(plan.entry-plan.initialSL);
      if(risk<=0) return false;
      double dropR=plan.direction*(state.protectedReference-structureClose)/risk;
      bool ready=state.count>=3 || (state.count>=2 && state.protectedReference>0 && dropR>=1.0-1e-9);
      return ready && IndPartialReady(plan,fill) &&
             plan.direction*(structureClose-plan.entry)>0 && plan.direction*(fill-CMarcoStagedTP::Stop(plan))>0;
     }

   static bool IndPartialReady(const SMarcoTPPlan &plan,double price)
     {
      double risk=plan.direction*(plan.entry-plan.initialSL);
      double reward=plan.direction*(price-plan.entry);
      return MathIsValidNumber(risk) && MathIsValidNumber(reward) && risk>0 &&
             reward+MathMax(1.0,risk)*1e-10>=risk;
     }

   static double PartialLots(double originalLots,int targets,double remaining,double step,double minimum)
     {
      if(originalLots<=0 || targets<=0 || step<=0 || minimum<=0) return 0;
      double lots=MathFloor((originalLots/(targets+1))/step+1e-8)*step;
      // Do not round a small allocation up or consume the reserved remainder.
      if(lots<minimum-1e-9 || originalLots*remaining-lots<minimum-1e-9) return 0;
      return lots;
     }

   static void Fill(SMarcoTPPlan &plan,double fraction,double price,datetime now,bool reversal,int kind=1)
     {
      fraction=MathMin(fraction,plan.remaining);
      if(fraction<=0) return;
      plan.realizedR+=fraction*plan.direction*(price-plan.entry)/MathAbs(plan.entry-plan.initialSL);
      plan.remaining=MathMax(0.0,plan.remaining-fraction);
      if(reversal)
        {
         plan.structureClosed[1]=fraction; plan.structurePrice[1]=price; plan.structureTime[1]=now;
         return;
        }
      // The volume grid bounds the number of successful partials. If a very
      // large position exceeds display capacity, aggregate its final record.
      int i=plan.count<MARCO_TP_CAPACITY ? plan.count++ : MARCO_TP_CAPACITY-1;
      double previous=plan.closed[i];
      plan.exitPrice[i]=(plan.exitPrice[i]*previous+price*fraction)/(previous+fraction);
      plan.kind[i]=kind; plan.closed[i]+=fraction; plan.fraction[i]=plan.closed[i];
      plan.price[i]=plan.exitPrice[i]; plan.exitTime[i]=now;
     }

   static void ObservePeak(const SMarcoTPPlan &plan,SGoldProfitFallback &fallback,double favourablePrice)
     {
      double risk=MathAbs(plan.entry-plan.initialSL);
      if(risk<=0 || fallback.disabled || plan.remaining<=1e-9) return;
      fallback.peakR=MathMax(fallback.peakR,plan.direction*(favourablePrice-plan.entry)/risk);
     }

   static void DisableFallback(SGoldProfitFallback &fallback)
     {
      fallback.disabled=true; fallback.awaitingAdjacent=false; fallback.consecutiveOpposing=0;
     }

   // One half close after a confirmed opposing structure gives back >=1R.
   // The second consecutive opposing structure holds; the third protects at entry.
   static int StructureFallback(SMarcoTPPlan &plan,SGoldProfitFallback &fallback,
                                datetime opened,datetime eventTime,int eventDirection,datetime now,
                                double structureClose,double fill,double originalLots,double step,double minimum)
     {
      if(fallback.disabled || plan.remaining<=1e-9) return 0;
      for(int i=0;i<plan.count;i++)
         if(plan.kind[i]==1 && plan.closed[i]>0) { DisableFallback(fallback); return 0; }
      if(eventTime<opened || now<=opened || eventTime<=fallback.seenEvent || eventTime>=now ||
         (eventDirection!=1 && eventDirection!=-1)) return 0;
      fallback.seenEvent=eventTime;
      if(eventDirection==plan.direction) { fallback.awaitingAdjacent=false; fallback.consecutiveOpposing=0; return 0; }
      double risk=MathAbs(plan.entry-plan.initialSL);
      if(risk<=0 || originalLots<=0 || step<=0 || minimum<=0) return 0;
      double currentR=plan.direction*(structureClose-plan.entry)/risk;
      bool profitable=currentR>0 && plan.direction*(fill-plan.entry)>0;
      bool protectRemainder=fallback.awaitingAdjacent;
      if(protectRemainder && ++fallback.consecutiveOpposing<3) return 0;
      fallback.awaitingAdjacent=false;
      fallback.consecutiveOpposing=0;
      // Preserve Gold's restriction against early profit exits in the SL area.
      if(!profitable || plan.direction*(fill-CMarcoStagedTP::Stop(plan))<=0) return 0;
      if(protectRemainder)
        {
         // A stop adjustment is not an exit: preserve volume, realised profit
         // and win/loss counters. Never loosen a stop already beyond entry.
         double previousStop=CMarcoStagedTP::Stop(plan);
         CMarcoStagedTP::TightenStop(plan,plan.entry);
         if(CMarcoStagedTP::Stop(plan)!=previousStop) plan.extensionTime=now;
         plan.sequence.closed[1]=0;
         plan.sequence.price[1]=CMarcoStagedTP::Stop(plan); plan.sequence.time[1]=now;
         return 2;
        }
      if(fallback.halfTaken || fallback.peakR-currentR<1.0-1e-9) return 0;
      int action=0;
      if(s_oneRDrop!=GOLD_ONE_R_BREAKEVEN)
        {
         double lots=MathFloor(originalLots*plan.remaining/(2.0*step)+1e-8)*step;
         if(lots>=minimum-1e-9 && lots>0 && originalLots*plan.remaining-lots>=minimum-1e-9)
           {
            double fraction=lots/originalLots;
            CMarcoStagedTP::Exit(plan,-1,fraction,fill,now);
            plan.sequence.closed[0]=fraction; action|=1;
           }
        }
      if(s_oneRDrop!=GOLD_ONE_R_CLOSE_HALF)
        {
         double previousStop=CMarcoStagedTP::Stop(plan);
         CMarcoStagedTP::TightenStop(plan,plan.entry);
         if(CMarcoStagedTP::Stop(plan)!=previousStop) plan.extensionTime=now;
         action|=2;
        }
      if(action==0) return 0;
      plan.sequence.price[0]=fill; plan.sequence.time[0]=now;
      fallback.halfTaken=true; fallback.awaitingAdjacent=true;
      fallback.consecutiveOpposing=1;
      return action;
     }
  };
ENUM_GOLD_ONE_R_DROP CGoldDeVanciExits::s_oneRDrop=GOLD_ONE_R_CLOSE_HALF;
#endif
