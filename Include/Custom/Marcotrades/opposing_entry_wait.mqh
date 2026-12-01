#ifndef MARCO_OPPOSING_ENTRY_WAIT_MQH
#define MARCO_OPPOSING_ENTRY_WAIT_MQH
#include <Custom\Marcotrades\opposing_sequence.mqh>

// Per-setup wait; never represents a fill or consumes an LB cluster.
struct SMarcoOpposingEntryWait
  {
   bool required, waiting;
   datetime since, sourceEvent;
   int sourceTF;
   int entryFrame; // Resolved per setup; zero in legacy states means M1.
   string sourceId;
   // Frozen at the first sequence-valid setup touch, using every eligible TF as-of
   // that touch. Later continuation must not retroactively activate this gate.
   datetime momentumTouch, momentumAfter, momentumConfirmTime, momentumConfirmAvailable;
   int momentumCount, momentumM1Count, momentumSetupCount;
   int momentumTF, momentumSelectedCount;
   SRejectionEvent momentumFirst;
   bool indGuardActive, indGuardReady, indGuardSweep;
   SRejectionEvent indGuardAnchor, indGuardCursor, indGuardTrigger;
   datetime indGuardOpposite;
   // This exception belongs only to an attempt armed at a valid LB touch.
   bool nearbyArmed,nearbyFailed,nearbyPairComplete,nearbyChecked;
   datetime nearbyTouch,nearbyMitigated,nearbyCheckedBar;
   double nearbyBoundary,nearbyDistance;
   SRejectionEvent nearbyFirst,nearbySecond;
  };

class CMarcoOpposingEntryWait
  {
public:
   static ENUM_TIMEFRAMES EntryTF(const SMarcoOpposingEntryWait &state)
     { return state.entryFrame>0 ? (ENUM_TIMEFRAMES)state.entryFrame : PERIOD_M1; }
   static bool ProPosition(string name,bool bull)
     { return name==(bull ? "BL-BOS" : "BR-BOS") || name==(bull ? "BL-CHoCH" : "BR-CHoCH"); }
   static bool Vicinity(double price,double low,double high,double buffer)
     {
      return MathIsValidNumber(price) && price>0 && low<=high && buffer>=0 &&
             price>=low-buffer && price<=high+buffer;
     }

   static bool OpposingSource(CTradeRejectionHistory &history,bool bull,datetime now,
                              ENUM_TIMEFRAMES tf,SRejectionEvent &event,string &id)
     {
      if(!history.Latest(now,event) || CMarcoOpposingSequence::Direction(event.name)!=(bull ? -1 : 1))
         return false;
      SRejectionEvent linked=event;
      for(int pass=0;pass<history.EventCount();pass++)
        {
         // A source may first be registered on the second structure. Use only
         // its currently available version, without backdating its availability.
         for(int z=history.ZoneCount()-1;z>=0;z--)
           {
            SRejectionLB lb;
            if(!history.ZoneAt(z,lb) || !history.ActiveSource(lb,bull,now,tf)) continue;
            if(lb.choch==linked.time ||
               (lb.available<=linked.available && CTradeRejection::OriginInside(linked.originTime,linked.originPrice,
                   lb.created,lb.mitigation,PeriodSeconds(tf),lb.low,lb.high,0)))
              { id=lb.id; return true; }
           }
         SRejectionEvent previous; bool found=false;
         for(int i=0;i<history.EventCount();i++)
           {
            SRejectionEvent candidate;
            if(!history.EventAt(i,now,candidate) || candidate.time>=linked.time) continue;
            if(!found || candidate.time>previous.time) { previous=candidate; found=true; }
           }
         if(!found || CMarcoOpposingSequence::Direction(previous.name)!=(bull ? -1 : 1)) break;
         linked=previous;
        }
      return false;
     }

   static bool Begin(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &history,
                     bool bull,datetime now,ENUM_TIMEFRAMES tf)
     {
      if(state.waiting) return true;
      if(state.required) { state.waiting=true; state.since=now; return true; }
      SRejectionEvent event; string id;
      if(!OpposingSource(history,bull,now,tf,event,id)) return false;
      state.required=true; state.waiting=true; state.since=now; state.sourceEvent=event.time;
      state.sourceTF=(int)tf; state.sourceId=id;
      return true;
     }

   // Evaluate the reset using only versions known at the touch. One reversal
   // does not erase the run; a later entry-TF structure with a new pivot must confirm it.
   static bool ResetPairComplete(CTradeRejectionHistory &history,CTradeRejectionHistory &m1,
                                 const SRejectionEvent &first,bool bull,datetime touch)
     {
      datetime interruption=0;
      for(int i=0;i<history.EventCount();i++)
        {
         SRejectionEvent event;
         if(!history.EventAt(i,touch,event) || event.time<=first.time ||
            CMarcoOpposingSequence::Direction(event.name)!=(bull ? -1 : 1)) continue;
         if(interruption==0 || event.available<interruption) interruption=event.available;
        }
      SRejectionEvent second; bool found=false;
      for(int i=0;i<m1.EventCount();i++)
        {
         SRejectionEvent event;
         if(!m1.EventAt(i,touch,event) || event.time<first.available ||
            event.available<=first.available || CMarcoOpposingSequence::Direction(event.name)==0 ||
            (interruption>0 && event.available>=interruption)) continue;
         if(ProPosition(event.name,bull) && !CMarcoOpposingSequence::SeparateOrigin(first,event)) continue;
         if(!found || event.time<second.time) { second=event; found=true; }
        }
      return found && ProPosition(second.name,bull) && CMarcoOpposingSequence::SeparateOrigin(first,second);
     }

   static int LinkedMomentum(CTradeRejectionHistory &history,CTradeRejectionHistory &m1,
                             bool bull,datetime touch,ENUM_TIMEFRAMES tf)
     {
      int opposing=bull ? -1 : 1;
      int consecutive=0;
      bool hasSource=false;
      datetime previous=0;
      // Event revisions are appended, so visit unique structural times in order.
      for(int pass=0;pass<history.EventCount();pass++)
        {
         SRejectionEvent linked; bool found=false;
         for(int e=0;e<history.EventCount();e++)
           {
            SRejectionEvent event;
            if(!history.EventAt(e,touch,event) || event.time<=previous ||
               CMarcoOpposingSequence::Direction(event.name)==0) continue;
            if(!found || event.time<linked.time) { linked=event; found=true; }
           }
         if(!found) break;
         previous=linked.time;
         if(CMarcoOpposingSequence::Direction(linked.name)!=opposing)
           {
            if(ProPosition(linked.name,bull) && ResetPairComplete(history,m1,linked,bull,touch))
              { consecutive=0; hasSource=false; }
            continue;
           }
         consecutive++;
         for(int z=history.ZoneCount()-1;z>=0;z--)
           {
            SRejectionLB lb;
            if(!history.ZoneAt(z,lb) || !history.ActiveSource(lb,bull,touch,tf)) continue;
            if(lb.choch==linked.time ||
               (lb.available<=linked.available && CTradeRejection::OriginInside(linked.originTime,linked.originPrice,
                   lb.created,lb.mitigation,PeriodSeconds(tf),lb.low,lb.high,0)))
               hasSource=true;
           }
        }
      // Additional opposing LBs may link the run, but never restart its count.
      return hasSource ? consecutive : 0;
     }

   static void ConsiderMomentum(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &history,CTradeRejectionHistory &m1,
                                ENUM_TIMEFRAMES tf,bool bull)
     {
      int count=LinkedMomentum(history,m1,bull,state.momentumTouch,tf);
      state.momentumCount=(int)MathMax(state.momentumCount,count);
      if(count<=3) return;
      if(state.momentumTF==0 || PeriodSeconds(tf)>PeriodSeconds((ENUM_TIMEFRAMES)state.momentumTF))
        { state.momentumTF=(int)tf; state.momentumSelectedCount=count; }
      state.required=true; state.waiting=true; state.since=state.momentumTouch;
     }

   static ENUM_TIMEFRAMES ConfirmationTF(const SMarcoOpposingEntryWait &state)
     { return state.indGuardSweep ? EntryTF(state) : (state.momentumCount>3 ? (ENUM_TIMEFRAMES)state.momentumTF : EntryTF(state)); }

   static void CaptureMomentum(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &m1,
                               CTradeRejectionHistory &setup,ENUM_TIMEFRAMES setupTF,bool bull,datetime touch,ENUM_TIMEFRAMES entryTF=PERIOD_M1)
     {
      state.entryFrame=(int)entryTF;
      if(touch<=0 || (state.momentumTouch>0 && state.momentumTouch<=touch)) return;
      state.momentumTouch=touch;
      state.momentumM1Count=LinkedMomentum(m1,m1,bull,touch,entryTF);
      state.momentumSetupCount=LinkedMomentum(setup,m1,bull,touch,setupTF);
      state.momentumCount=(int)MathMax(state.momentumM1Count,state.momentumSetupCount);
      state.momentumTF=0; state.momentumSelectedCount=0;
      state.momentumAfter=0; state.momentumConfirmTime=0; state.momentumConfirmAvailable=0; ZeroMemory(state.momentumFirst);
      ConsiderMomentum(state,m1,m1,entryTF,bull);
      ConsiderMomentum(state,setup,m1,setupTF,bull);
     }

   // Vicinity belongs to the CHoCH swing, not its break candle or fill price.
   static bool FirstReady(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &m1,bool bull,
                     datetime now,double low,double high,double buffer,
                     SRejectionEvent &event,ENUM_TIMEFRAMES tf=PERIOD_M1,bool allowBOS=false)
     {
      int seconds=PeriodSeconds(tf);
      if(seconds<=0) return false;
      if(!state.waiting || !m1.Latest(now,event) ||
         (event.name!=(bull ? "BL-CHoCH" : "BR-CHoCH") &&
          (!allowBOS || event.name!=(bull ? "BL-BOS" : "BR-BOS"))) ||
         event.time<state.since-state.since%seconds || event.available<=state.since || event.available>now || now>=event.available+PeriodSeconds(EntryTF(state)) ||
         event.originTime<=0 || event.originTime>event.time ||
         !Vicinity(event.originPrice,low,high,buffer)) return false;
      return true;
     }

   static bool BaseReady(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &m1,
                     CTradeRejectionHistory &setup,ENUM_TIMEFRAMES setupTF,bool bull,
                     datetime now,double low,double high,double buffer,SRejectionEvent &event)
     {
      if(state.momentumCount<=3) return FirstReady(state,m1,bull,now,low,high,buffer,event,EntryTF(state));
      if(!state.waiting || setupTF!=ConfirmationTF(state)) return false;
      if(state.momentumFirst.time<=0)
        {
         SRejectionEvent first;
         if(!FirstReady(state,setup,bull,now,low,high,buffer,first,setupTF,true) || first.time<=state.momentumAfter) return false;
         state.momentumFirst=first; state.momentumConfirmTime=0; state.momentumConfirmAvailable=0;
         PrintFormat("[MOMENTUM FIRST] side=%s tf=%s structure=%s first=%s protected_time=%s protected_price=%.8f; waiting for a later entry-TF structure.",
                     bull ? "BUY" : "SELL",EnumToString(setupTF),first.name,TimeToString(first.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(first.originTime,TIME_DATE|TIME_SECONDS),first.originPrice);
        }
      SRejectionEvent current,next; bool haveFirst=false,haveNext=false,setupReversed=false;
      int direction=bull ? 1 : -1;
      for(int i=0;i<setup.EventCount();i++)
        {
         SRejectionEvent candidate;
         if(!setup.EventAt(i,now,candidate)) continue;
         if(candidate.time==state.momentumFirst.time) { current=candidate; haveFirst=true; }
         if(candidate.time>state.momentumFirst.time && CMarcoOpposingSequence::Direction(candidate.name)==-direction)
            setupReversed=true;
        }
      for(int i=0;i<m1.EventCount();i++)
        {
         SRejectionEvent candidate;
         if(!m1.EventAt(i,now,candidate)) continue;
         // An M1 candle closing with/before the setup CHoCH cannot be step two.
         // Select the first subsequent structure, not a convenient later one.
         if(candidate.time<state.momentumFirst.available || candidate.available<=state.momentumFirst.available ||
            CMarcoOpposingSequence::Direction(candidate.name)==0) continue;
         if(ProPosition(candidate.name,bull) &&
            !CMarcoOpposingSequence::SeparateOrigin(state.momentumFirst,candidate)) continue;
         if(!haveNext || candidate.time<next.time) { next=candidate; haveNext=true; }
        }
      if(!haveFirst || setupReversed || !ProPosition(current.name,bull) ||
         (haveNext && !ProPosition(next.name,bull)))
        {
         // A failed CHoCH cannot be paired with a later non-adjacent event.
         state.momentumAfter=state.momentumFirst.time;
         ZeroMemory(state.momentumFirst); state.momentumConfirmTime=0; state.momentumConfirmAvailable=0;
         return false;
        }
      if(!haveNext || next.available<=state.momentumFirst.available || next.available>now) return false;
      if(now>=next.available+PeriodSeconds(EntryTF(state)))
        {
         state.momentumAfter=state.momentumFirst.time;
         ZeroMemory(state.momentumFirst); state.momentumConfirmTime=0; state.momentumConfirmAvailable=0;
         return false;
        }
      if(!Vicinity(state.momentumFirst.originPrice,low,high,buffer)) return false;
      if(state.momentumConfirmTime!=next.time)
         PrintFormat("[TF-M1 MOMENTUM READY] side=%s first_tf=%s first=%s second=%s available=%s; enter at next executable quote if all remaining checks pass; SL uses first structure's protected low/high.",
                     bull ? "BUY" : "SELL",EnumToString(setupTF),TimeToString(state.momentumFirst.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(next.time,TIME_DATE|TIME_SECONDS),TimeToString(next.available,TIME_DATE|TIME_SECONDS));
      state.momentumConfirmTime=next.time;
      state.momentumConfirmAvailable=next.available;
      event=state.momentumFirst; // Immutable protected low/high recorded when this structure confirmed.
      return true;
     }

   static bool FindEvent(CTradeRejectionHistory &history,datetime time,datetime now,SRejectionEvent &event)
     {
      for(int i=0;i<history.EventCount();i++)
         if(history.EventAt(i,now,event) && event.time==time) return true;
      return false;
     }

   static void CancelIndGuard(SMarcoOpposingEntryWait &state,datetime now)
     {
      if(state.nearbyArmed) state.nearbyFailed=true;
      // Reset this attempt, not the setup's touch/usage or cluster registry.
      state.indGuardActive=false; state.indGuardReady=false; state.indGuardSweep=false;
      state.indGuardOpposite=0; state.since=now;
      state.momentumAfter=state.momentumFirst.time;
      ZeroMemory(state.momentumFirst);
      state.momentumConfirmTime=0; state.momentumConfirmAvailable=0;
      Print("[IND CONFIRMATION SKIP] sequence failed/expired; future valid attempts remain eligible.");
     }

   static bool IndGuardReady(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &m1,
                            bool bull,datetime now,SRejectionEvent &event)
     {
      if(state.indGuardReady)
        {
         SRejectionEvent current;
         if(now>=state.indGuardTrigger.available+PeriodSeconds(EntryTF(state)) ||
            !FindEvent(m1,state.indGuardTrigger.time,now,current) || !ProPosition(current.name,bull))
           { CancelIndGuard(state,now); return false; }
         event=state.indGuardAnchor; return true;
        }
      SRejectionEvent next; bool found=false;
      for(int i=0;i<m1.EventCount();i++)
        {
         SRejectionEvent candidate;
         if(!m1.EventAt(i,now,candidate) || candidate.time<=state.indGuardCursor.time ||
            candidate.time<state.indGuardCursor.available || CMarcoOpposingSequence::Direction(candidate.name)==0) continue;
         if(!found || candidate.time<next.time) { next=candidate; found=true; }
        }
      if(!found) return false;
      string sweep=bull ? "BSL-Swept" : "SSL-Swept";
      bool converted=next.name==sweep;
      if(state.indGuardOpposite>0 && next.time!=state.indGuardOpposite)
        { CancelIndGuard(state,now); return false; }
      if(converted || CMarcoOpposingSequence::Direction(next.name)==(bull ? -1 : 1))
        {
         state.indGuardOpposite=next.time;
         SRejectionEvent confirming; bool haveConfirm=false;
         for(int i=0;i<m1.EventCount();i++)
           {
            SRejectionEvent candidate;
            if(!m1.EventAt(i,now,candidate) || candidate.time<=next.time ||
               CMarcoOpposingSequence::Direction(candidate.name)==0) continue;
            if(!haveConfirm || candidate.time<confirming.time) { confirming=candidate; haveConfirm=true; }
           }
         if(!haveConfirm) return false;
         // The exact adjacent opposite event must be renamed by this next event.
         if(!converted || !ProPosition(confirming.name,bull) || confirming.available!=next.available ||
            confirming.originTime<=0 || confirming.originPrice<=0 || now>=confirming.available+PeriodSeconds(EntryTF(state)))
           { CancelIndGuard(state,now); return false; }
         // The confirming like structure records the newly protected sweep pivot.
         state.indGuardAnchor=confirming; state.indGuardSweep=true;
         state.indGuardTrigger=confirming;
        }
      else if(ProPosition(next.name,bull))
        {
         // An overlapping origin or another mitigating leg cannot release the wait.
         if(next.originTime<state.indGuardCursor.available ||
            m1.MitigatedOppositeIndBetween(state.indGuardCursor.available,next.available,bull))
           { state.indGuardCursor=next; return false; }
         if(now>=next.available+PeriodSeconds(EntryTF(state))) { CancelIndGuard(state,now); return false; }
         state.indGuardTrigger=next;
        }
      else { CancelIndGuard(state,now); return false; }
      state.indGuardReady=true;
      PrintFormat("[IND CONFIRMATION READY] side=%s sweep=%s confirmation=%s available=%s protected_time=%s protected_price=%.8f",
                  bull ? "BUY" : "SELL",state.indGuardSweep ? "yes" : "no",
                  TimeToString(state.indGuardTrigger.time,TIME_DATE|TIME_SECONDS),
                  TimeToString(state.indGuardTrigger.available,TIME_DATE|TIME_SECONDS),
                  TimeToString(state.indGuardAnchor.originTime,TIME_DATE|TIME_SECONDS),state.indGuardAnchor.originPrice);
      event=state.indGuardAnchor; return true;
     }

   static bool Ready(SMarcoOpposingEntryWait &state,CTradeRejectionHistory &m1,
                     CTradeRejectionHistory &setup,ENUM_TIMEFRAMES setupTF,bool bull,
                     datetime now,double low,double high,double buffer,SRejectionEvent &event)
     {
      if(state.indGuardActive) return IndGuardReady(state,m1,bull,now,event);
      if(!BaseReady(state,m1,setup,setupTF,bull,now,low,high,buffer,event)) return false;
      SRejectionEvent last=event;
      bool dirty=state.momentumCount>3 ? setup.MitigatedOppositeInd(event,bull) : m1.MitigatedOppositeInd(event,bull);
      if(state.momentumCount>3)
        {
         if(!FindEvent(m1,state.momentumConfirmTime,now,last)) return false;
         // Cover the whole pair, including mitigation between the first close
         // and the second protected pivot. Observations remain bounded by the
         // final confirmation's availability on both participating histories.
         dirty=dirty || setup.MitigatedOppositeIndBetween(event.originTime,last.available,bull) ||
                        m1.MitigatedOppositeIndBetween(event.originTime,last.available,bull);
        }
      return CheckIndConfirmations(state,bull,setupTF,dirty,event,last);
     }

   static bool CheckIndConfirmations(SMarcoOpposingEntryWait &state,bool bull,ENUM_TIMEFRAMES setupTF,
                                     bool dirty,const SRejectionEvent &event,const SRejectionEvent &last)
     {
      if(!dirty) return true;
      state.indGuardActive=true; state.indGuardReady=false; state.indGuardSweep=false;
      state.indGuardOpposite=0; state.indGuardAnchor=event; state.indGuardCursor=last;
      PrintFormat("[IND CONFIRMATION WAIT] side=%s first_tf=%s first=%s last=%s; opposite IND mitigated; waiting for adjacent entry-TF confirmation.",
                  bull ? "BUY" : "SELL",EnumToString(setupTF),TimeToString(event.time,TIME_DATE|TIME_SECONDS),
                  TimeToString(last.time,TIME_DATE|TIME_SECONDS));
      return false;
     }

   static datetime EntryBar(const SMarcoOpposingEntryWait &state,const SRejectionEvent &first)
     { return state.indGuardReady ? state.indGuardTrigger.time : (state.nearbyPairComplete && state.momentumCount<=3 ? state.nearbySecond.time : (state.momentumCount>3 ? state.momentumConfirmTime : first.time)); }

   static datetime EntryAvailable(const SMarcoOpposingEntryWait &state,const SRejectionEvent &first)
     {
      if(state.indGuardReady) return state.indGuardTrigger.available;
      if(state.nearbyPairComplete && state.momentumCount<=3) return state.nearbySecond.available;
      return state.momentumCount>3 ? state.momentumConfirmAvailable : first.available;
     }

   // Only the exact CHoCH on its recorded timeframe used by this entry can activate this extension.
   // Revisions are read as-of now; an old chart label cannot supply future data.
   static bool FailedEntry(CTradeRejectionHistory &m1,SMarcoTPPlan &plan,
                           datetime opened,datetime now,double price,SMarcoSequenceSignal &signal,ENUM_TIMEFRAMES tf=PERIOD_M1)
     {
      if(plan.reversalEntryEvent<=0 || plan.reversalEntryDone || now<=opened ||
         (plan.reversalEntryTF>0 ? plan.reversalEntryTF : (int)PERIOD_M1)!=(int)tf) return false;
      SRejectionEvent first,next; bool haveFirst=false,haveNext=false;
      for(int i=0;i<m1.EventCount();i++)
        {
         SRejectionEvent event;
         if(!m1.EventAt(i,now,event)) continue;
         if(event.time==plan.reversalEntryEvent) { first=event; haveFirst=true; }
         if(event.time<=plan.reversalEntryEvent || CMarcoOpposingSequence::Direction(event.name)==0) continue;
         if(!haveNext || event.time<next.time) { next=event; haveNext=true; }
        }
      if(!haveFirst || !haveNext || next.available<=opened) return false;
      if(next.name==(plan.direction==1 ? "BL-BOS" : "BR-BOS"))
        { plan.reversalEntryDone=true; return false; }
      if(first.name!=(plan.direction==1 ? "SSL-Swept" : "BSL-Swept") ||
         CMarcoOpposingSequence::Direction(next.name)!=-plan.direction) return false;
      plan.reversalEntryDone=true;
      if(plan.direction*(price-plan.entry)>=0) return false;
      plan.sequence.step=2; plan.sequence.tf=(int)tf;
      plan.sequence.firstEvent=plan.reversalEntryEvent; plan.sequence.firstProfit=false;
      plan.sequence.pending=true; plan.sequence.share=1.0; plan.sequence.requestedLots=0;
      signal.action=2; signal.step=2; signal.tf=(int)tf;
      signal.eventTime=next.time; signal.lbId=EnumToString(tf)+" entry CHoCH reclassified as sweep";
      signal.share=1.0; signal.profit=false;
      return true;
     }
  };
#endif
