#ifndef MARCO_MISSED_ENTRY_RECOVERY_MQH
#define MARCO_MISSED_ENTRY_RECOVERY_MQH

// Pure recovery policy. Callers supply the original chronological replay entry,
// complete quote history and the result of ALL current touch/prevention checks.
// This policy never declares a touch, changes a structure, or submits an order.
enum ENUM_MARCO_RECOVERY_DECISION
  {
   RECOVERY_WAIT=0,
   RECOVERY_ALLOW=1,
   RECOVERY_SKIP=2
  };

struct SMarcoMissedEntry
  {
   string setupId;
   int direction;
   long entryMsc, observedMsc;
   double entryPrice, lastBid, lastAsk;
   long profitMsc, lossMsc, neutralMsc;
   bool completeHistory, virtualClosed, retired, entered;
  };

class CMarcoMissedEntryRecovery
  {
public:
   static bool QuoteValid(double bid,double ask)
     { return MathIsValidNumber(bid) && MathIsValidNumber(ask) && bid>0 && ask>=bid; }

   // The identity and original entry may be set once only. Later CHoCH/BOS
   // signals cannot change either the price reference or its starting time.
   static bool Begin(SMarcoMissedEntry &state,string id,int direction,long at,
                     double entry,double bid,double ask)
     {
      if(state.entryMsc!=0 || id=="" || (direction!=1 && direction!=-1) || at<=0 ||
         !MathIsValidNumber(entry) || entry<=0 || !QuoteValid(bid,ask)) return false;
      ZeroMemory(state);
      state.setupId=id; state.direction=direction; state.entryMsc=at; state.observedMsc=at;
      state.entryPrice=entry; state.lastBid=bid; state.lastAsk=ask;
      state.completeHistory=true;
      return true;
     }

   // A quote holds until the next quote: weight elapsed milliseconds, not tick
   // counts, candle counts or excursion size. Equal-price time is neutral.
   static bool Observe(SMarcoMissedEntry &state,long at,double bid,double ask)
     {
      if(state.entryMsc<=0 || !state.completeHistory || at<state.observedMsc || !QuoteValid(bid,ask))
        { state.completeHistory=false; return false; }
      long elapsed=at-state.observedMsc;
      double distance=state.direction*((state.direction==1 ? state.lastBid : state.lastAsk)-state.entryPrice);
      if(distance>0) state.profitMsc+=elapsed;
      else if(distance<0) state.lossMsc+=elapsed;
      else state.neutralMsc+=elapsed;
      state.observedMsc=at; state.lastBid=bid; state.lastAsk=ask;
      return true;
     }

   static ENUM_MARCO_RECOVERY_DECISION Evaluate(SMarcoMissedEntry &state,long now,
                          bool returnedToOriginalEntry,bool validTouch,bool allPreventionRulesPass)
     {
      if(state.retired || state.entered) return RECOVERY_SKIP;
      if(state.virtualClosed) { state.retired=true; return RECOVERY_SKIP; }
      // A restricted/invalid touch cannot consume or authorize recovery.
      if(!returnedToOriginalEntry || !validTouch || !allPreventionRulesPass) return RECOVERY_WAIT;
      if(!state.completeHistory || state.entryMsc<=0 || state.observedMsc!=now)
         return RECOVERY_WAIT;
      long total=state.profitMsc+state.lossMsc+state.neutralMsc;
      if(total<=0 || total!=now-state.entryMsc) return RECOVERY_WAIT;
      if(state.profitMsc<=total-state.profitMsc)
        { state.retired=true; return RECOVERY_SKIP; }
      return RECOVERY_ALLOW;
     }
  };
#endif
