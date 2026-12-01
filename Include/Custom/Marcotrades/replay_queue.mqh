#ifndef MARCO_REPLAY_QUEUE_MQH
#define MARCO_REPLAY_QUEUE_MQH
// Included after CMarcoSimulationBatch. The queue owns scheduling, not instances.
// Provisional results are not collected until the complete two-pass run finishes.
class CMarcoReplayQueue
  {
private:
   int cursor,pass,groupEnd;
   bool active,initialized,done;
public:
   string progress;
   CMarcoReplayQueue() { Reset(); }
   void Reset() { cursor=0; pass=0; groupEnd=0; active=false; initialized=false; done=false; progress="Preparing history"; }
   int Pending(CMarcoBacktestInstance* &items[])
     {
      int count=0;
      for(int i=0;i<ArraySize(items);i++) if(items[i]!=NULL && items[i].m_replayState==REPLAY_PENDING_HISTORY) count++;
      return count;
     }
   void Init(CMarcoBacktestInstance* &items[])
     {
      Reset(); g_marcoCalculations.BeginCycle();
      // Initiate all selected streams before deciding which symbols can run.
      for(int i=0;i<ArraySize(items);i++)
        {
         CMarcoBacktestInstance *item=items[i];
         MqlRates requested[];
         datetime from=CMarcoHistoryContext::DayStart(item.m_startWindow)-86400;
         g_marcoCalculations.Rates(item.m_symbol,item.m_tradeTF,from,item.m_endWindow,requested);
         g_marcoCalculations.Rates(item.m_symbol,item.EntryFrame(),from,item.m_endWindow,requested);
         if(item.m_enableVicinityExit) g_marcoCalculations.Rates(item.m_symbol,item.m_tpVicinityTF,from,item.m_endWindow,requested);
        }
      for(int i=0;i<ArraySize(items);i++)
        {
         bool ready=items[i].HistoryReady();
         items[i].m_replayState=ready ? REPLAY_READY : REPLAY_PENDING_HISTORY;
         items[i].m_simComplete=!ready; items[i].m_simFailed=!ready;
         if(!ready) Print("[HISTORY PENDING] ",items[i].m_historyDiagnostic);
        }
      initialized=true;
     }
   bool Pump(CMarcoBacktestInstance* &items[],const SMarcoSimulationConfig &config)
     {
      if(done) return true;
      if(!initialized) { Init(items); return false; }
      g_marcoCalculations.BeginCycle();
      if(cursor>=ArraySize(items))
        {
         if(pass==0) { pass=1; cursor=0; active=false; progress="Rechecking pending history"; return false; }
         done=true; progress="Simulation complete"; return true;
        }
      if(!active)
        {
         groupEnd=cursor+1;
         while(groupEnd<ArraySize(items) && items[groupEnd].m_symbol==items[cursor].m_symbol) groupEnd++;
         bool replay=(pass==0);
         if(pass==1)
           {
            replay=false;
            for(int i=cursor;i<groupEnd;i++)
               if(items[i].m_replayState==REPLAY_PENDING_HISTORY)
                 {
                  if(items[i].HistoryReady()) { items[i].m_replayState=REPLAY_READY; replay=true; }
                  else { items[i].m_replayState=REPLAY_SKIPPED; Print("[HISTORY SKIPPED AFTER RECHECK] ",items[i].m_historyDiagnostic); }
                 }
           }
         if(!replay) { cursor=groupEnd; return false; }
         // No other symbol is running. Global restrictions are symbol-specific.
         // Rebuild ALL ready siblings when a late TF joins; never append it to
         // trades that were admitted without its clusters/preference decisions.
         CMarcoBacktestInstance::ResetGlobalTrades();
         for(int i=cursor;i<groupEnd;i++)
            if(items[i].m_replayState==REPLAY_READY || (pass==1 && items[i].m_replayState==REPLAY_COMPLETE))
              { items[i].ResetReplay(); items[i].m_replayState=REPLAY_RUNNING; }
         PrintFormat("[SIMULATION START] %s pass=%d pending=%d",items[cursor].m_symbol,pass+1,Pending(items));
         active=true;
        }
      bool finished=CMarcoSimulationBatch::Pump(items,cursor,groupEnd,config,50);
      datetime at=0;
      for(int i=cursor;i<groupEnd;i++)
        {
         datetime next=items[i].NextSimulationTime();
         if(next>0 && (at==0 || next<at)) at=next;
        }
      progress=StringFormat("%s | replay %s | pass %d | pending %d",items[cursor].m_symbol,
         at>0 ? TimeToString(at,TIME_DATE|TIME_MINUTES) : "finishing",pass+1,Pending(items));
      if(!finished) return false;
      if(pass==1)
         for(int i=cursor;i<groupEnd;i++) if(items[i].m_replayState==REPLAY_PENDING_HISTORY)
           { items[i].m_replayState=REPLAY_SKIPPED; Print("[SIMULATION SKIPPED] ",items[i].m_symbol," ",EnumToString(items[i].m_tradeTF),": initialization failed after recheck"); }
      cursor=groupEnd; active=false;
      return false;
     }
   string Summary(CMarcoBacktestInstance* &items[])
     {
      int complete=0; string skipped="";
      for(int i=0;i<ArraySize(items);i++)
         if(items[i].m_replayState==REPLAY_COMPLETE) complete++;
         else skipped+=(skipped=="" ? "" : ", ")+items[i].m_symbol+" "+EnumToString(items[i].m_tradeTF);
      return StringFormat("Attempted %d; completed %d; skipped %d.",ArraySize(items),complete,ArraySize(items)-complete)+
         (skipped=="" ? "" : " Incomplete coverage: "+skipped);
     }
  };
#endif
