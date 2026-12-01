#ifndef MARCO_NEARBY_IND_WAIT_MQH
#define MARCO_NEARBY_IND_WAIT_MQH
#include <Custom\Marcotrades\opposing_entry_wait.mqh>
#include <Custom\Marcotrades\sl_buffer.mqh>

class CMarcoNearbyIndWait
  {
public:
   static bool Pending(const SMarcoOpposingEntryWait &state,int touches)
     { return state.nearbyArmed && !state.nearbyFailed && touches==0; }

   static bool KeepAfterRemoval(SMarcoOpposingEntryWait &state,bool physicallyMitigated)
     {
      if(physicallyMitigated) return true;
      state.nearbyFailed=true;
      Print("[NEARBY LIKE IND CANCELLED] original LB source invalidated without physical mitigation.");
      return false;
     }

   static bool Arm(SMarcoOpposingEntryWait &state,datetime touch,double boundary,double distance,int matches)
     {
      if(state.nearbyArmed || touch<=0 || matches<=0 || distance<0) return false;
      state.nearbyArmed=true; state.nearbyFailed=false; state.nearbyPairComplete=false;
      state.nearbyTouch=touch; state.nearbyBoundary=boundary; state.nearbyDistance=distance;
      state.nearbyMitigated=0; state.required=true; state.waiting=true;
      return true;
     }

   // Two separate, adjacent directional events, both confirmed after mitigation.
   // Their originating pivots may overlap: there is no M1/M1 origin restriction.
   static bool Pair(CTradeRejectionHistory &m1,bool bull,datetime after,datetime now,
                    SRejectionEvent &first,SRejectionEvent &second)
     {
      ZeroMemory(first); ZeroMemory(second);
      datetime previous=0;
      for(int pass=0;pass<m1.EventCount();pass++)
        {
         SRejectionEvent next; bool found=false;
         for(int i=0;i<m1.EventCount();i++)
           {
            SRejectionEvent candidate;
            if(!m1.EventAt(i,now,candidate) || candidate.time<=previous || candidate.available<=after ||
               candidate.time<after || CMarcoOpposingSequence::Direction(candidate.name)==0) continue;
            if(!found || candidate.time<next.time) { next=candidate; found=true; }
           }
         if(!found) break;
         previous=next.time;
         if(!CMarcoOpposingEntryWait::ProPosition(next.name,bull))
           { ZeroMemory(first); ZeroMemory(second); continue; }
         if(first.time<=0) first=next;
         else if(next.available>first.available)
           { if(second.time>0) first=second; second=next; }
        }
      return first.time>0 && second.time>first.time && second.available>first.available;
     }

   static bool Ready(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &m1,
                     CTradeRejectionHistory &selected,ENUM_TIMEFRAMES tf,bool bull,datetime now,SRejectionEvent &event)
     {
      if(state.nearbyFailed || state.nearbyMitigated<=0) return false;
      if(state.indGuardActive)
        {
         if(!state.nearbyPairComplete)
           {
            if(!Pair(m1,bull,state.nearbyMitigated,now,state.nearbyFirst,state.nearbySecond)) return false;
            state.nearbyPairComplete=true;
           }
         return CMarcoOpposingEntryWait::Ready(state,m1,selected,tf,bull,now,0,1.0e100,0,event);
        }
      bool momentumReady=true;
      bool higherMomentum=state.momentumCount>3 && tf!=CMarcoOpposingEntryWait::EntryTF(state);
      // Preserve the stronger HTF -> later entry-TF rule whenever opposing momentum qualifies.
      if(higherMomentum)
         momentumReady=CMarcoOpposingEntryWait::Ready(state,m1,selected,tf,bull,now,0,1.0e100,0,event);
      SRejectionEvent first,second;
      if(!Pair(m1,bull,state.nearbyMitigated,now,first,second)) return false;
      if(now>=second.available+PeriodSeconds(CMarcoOpposingEntryWait::EntryTF(state))) return false;
      state.nearbyFirst=first; state.nearbySecond=second; state.nearbyPairComplete=true;
      if(!momentumReady) return false;
      if(!higherMomentum)
        {
         event=first;
         state.momentumFirst=first;
         state.momentumConfirmTime=second.time; state.momentumConfirmAvailable=second.available;
        }
      bool dirty=m1.MitigatedOppositeInd(first,bull) || m1.MitigatedOppositeInd(second,bull) ||
                 m1.MitigatedOppositeIndBetween(first.available,second.available,bull);
      return CMarcoOpposingEntryWait::CheckIndConfirmations(state,bull,tf,dirty,event,second);
     }
  };
#endif
