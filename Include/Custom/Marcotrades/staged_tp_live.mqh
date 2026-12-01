#ifndef MARCO_STAGED_TP_LIVE_MQH
#define MARCO_STAGED_TP_LIVE_MQH
#include <Trade\Trade.mqh>
#include <Custom\Marcotrades\staged_tp.mqh>

#define MARCO_TP_HALF MARCO_TP_CAPACITY
#define MARCO_TP_FULL (MARCO_TP_CAPACITY+1)
#define MARCO_TP_SEQUENCE (MARCO_TP_CAPACITY+2)
#define MARCO_TP_SEQUENCE_FULL (MARCO_TP_CAPACITY+3)
#define MARCO_TP_VICINITY (MARCO_TP_CAPACITY+4)
#define MARCO_TP_GIVEBACK (2*MARCO_TP_CAPACITY+4)
#define MARCO_TP_STATE_BYTES(count) (676+((count)-3)*52)

struct SMarcoLiveTPState
  {
   SMarcoTPPlan plan;
   SMarcoExtensionState extension;
   double lots, riskCash;
   int pendingStage; // Normal stage indices or the disjoint MARCO_TP_* action codes.
   double pendingBefore, pendingVolume;
   ulong pendingOrder;
   datetime retryAt;
   int structureAction; // Durable intent: 1=half remaining, 2=full close.
  };

// Per-position durable state is separate from the daily report, so partial exits
// survive a chart/input restart and journal rewrites. Never recalculate target zones.
class CMarcoLiveStagedTP
  {
public:
   static ulong Select(ulong identifier)
     {
      for(int i=PositionsTotal()-1; i>=0; i--)
        {
         ulong ticket=PositionGetTicket(i);
         if(ticket>0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==identifier) return ticket;
        }
      return 0;
     }
   static string Path(long magic, ulong identifier)
     {
      return "marcotrades\\LiveEA\\TP_"+IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+"_"+
             IntegerToString(magic)+"_"+IntegerToString(identifier)+".bin";
     }
   static bool Save(long magic, ulong identifier, const SMarcoLiveTPState &state)
     {
      if(state.plan.count<1 || state.plan.count>MARCO_TP_CAPACITY) return false;
      FolderCreate("marcotrades"); FolderCreate("marcotrades\\LiveEA");
      string path=Path(magic,identifier), temp=path+".tmp";
      int f=FileOpen(temp,FILE_WRITE|FILE_BIN|FILE_UNICODE);
      if(f==INVALID_HANDLE) return false;
      FileWriteInteger(f,10); FileWriteInteger(f,state.plan.count); FileWriteInteger(f,state.plan.direction);
      FileWriteDouble(f,state.plan.entry); FileWriteDouble(f,state.plan.initialSL);
      FileWriteDouble(f,state.plan.remaining); FileWriteDouble(f,state.plan.realizedR);
      FileWriteInteger(f,state.plan.breakeven ? 1 : 0);
      FileWriteDouble(f,state.lots); FileWriteDouble(f,state.riskCash);
      for(int i=0;i<state.plan.count;i++)
        {
         FileWriteInteger(f,state.plan.kind[i]);
         FileWriteDouble(f,state.plan.price[i]); FileWriteDouble(f,state.plan.fraction[i]);
         FileWriteDouble(f,state.plan.closed[i]); FileWriteDouble(f,state.plan.exitPrice[i]);
         FileWriteLong(f,(long)state.plan.exitTime[i]); FileWriteLong(f,(long)state.plan.vicinityTime[i]);
        }
      FileWriteInteger(f,state.pendingStage); FileWriteDouble(f,state.pendingBefore);
      FileWriteDouble(f,state.pendingVolume); FileWriteLong(f,(long)state.pendingOrder);
      FileWriteLong(f,(long)state.retryAt);
      for(int i=0;i<2;i++)
        {
         FileWriteDouble(f,state.plan.structureClosed[i]); FileWriteDouble(f,state.plan.structurePrice[i]);
         FileWriteLong(f,(long)state.plan.structureTime[i]);
        }
      FileWriteInteger(f,state.structureAction);
      FileWriteDouble(f,state.plan.protectedSL); FileWriteInteger(f,state.plan.extensionCount);
      FileWriteLong(f,(long)state.plan.extensionTime);
      int keys=StringLen(state.extension.seen); FileWriteInteger(f,keys);
      if(keys>0) FileWriteString(f,state.extension.seen,keys);
      for(int i=0;i<2;i++) FileWriteLong(f,(long)state.plan.sequence.seen[i]);
      FileWriteInteger(f,state.plan.sequence.step); FileWriteInteger(f,state.plan.sequence.tf);
      FileWriteLong(f,(long)state.plan.sequence.firstEvent);
      FileWriteInteger(f,state.plan.sequence.firstProfit ? 1 : 0);
      FileWriteInteger(f,state.plan.sequence.pending ? 1 : 0);
      FileWriteDouble(f,state.plan.sequence.share); FileWriteDouble(f,state.plan.sequence.requestedLots);
      for(int i=0;i<2;i++)
        {
         FileWriteDouble(f,state.plan.sequence.closed[i]); FileWriteDouble(f,state.plan.sequence.price[i]);
         FileWriteLong(f,(long)state.plan.sequence.time[i]);
        }
      FileWriteLong(f,(long)state.plan.reversalEntryEvent);
      FileWriteInteger(f,state.plan.reversalEntryDone ? 1 : 0);
      FileWriteInteger(f,state.plan.reversalEntryTF>0 ? state.plan.reversalEntryTF : (int)PERIOD_M1);
      for(int i=2;i<MARCO_OPPOSING_TF_SLOTS;i++) FileWriteLong(f,(long)state.plan.sequence.seen[i]);
      FileWriteInteger(f,state.plan.giveback.profitBooked ? 1 : 0);
      FileWriteInteger(f,state.plan.giveback.armed ? 1 : 0);
      FileWriteInteger(f,state.plan.giveback.done ? 1 : 0);
      FileWriteInteger(f,state.plan.giveback.pending ? 1 : 0);
      FileWriteDouble(f,state.plan.giveback.peakR); FileWriteDouble(f,state.plan.giveback.lastQuote);
      FileWriteDouble(f,state.plan.giveback.closed); FileWriteDouble(f,state.plan.giveback.price);
      FileWriteLong(f,(long)state.plan.giveback.quoteTime); FileWriteLong(f,(long)state.plan.giveback.confirmed);
      FileWriteLong(f,(long)state.plan.giveback.time);
      FileFlush(f);
      bool complete=FileTell(f)==(ulong)(MARCO_TP_STATE_BYTES(state.plan.count)+keys*2);
      FileClose(f);
      return complete && FileMove(temp,0,path,FILE_REWRITE);
     }
   static bool Load(long magic, ulong identifier, SMarcoLiveTPState &state)
     {
      ZeroMemory(state); state.pendingStage=-1;
      int f=FileOpen(Path(magic,identifier),FILE_READ|FILE_BIN|FILE_UNICODE);
      if(f==INVALID_HANDLE) return false;
      ulong size=FileSize(f); int version=FileReadInteger(f);
      if(!((version==1 && size==256) || (version==2 && size==308) ||
           (version==3 && size>=332 && size<=2000332) || ((version==4 || version==5) && size>=436 && size<=2000436) || (version==6 && size>=448 && size<=2000448) || (version==7 && size>=452 && size<=2000452) || (version==8 && size>=604 && size<=2000604) || (version==9 && size>=676 && size<=2000676) || (version==10 && size>=MARCO_TP_STATE_BYTES(1) && size<=2000000+MARCO_TP_STATE_BYTES(MARCO_TP_CAPACITY)))) { FileClose(f); return false; }
      state.plan.count=FileReadInteger(f); state.plan.direction=FileReadInteger(f);
      if(state.plan.count<1 || state.plan.count>(version>=10 ? MARCO_TP_CAPACITY : 3)) { FileClose(f); return false; }
      if(version>=10 && size<(ulong)MARCO_TP_STATE_BYTES(state.plan.count)) { FileClose(f); return false; }
      state.plan.entry=FileReadDouble(f); state.plan.initialSL=FileReadDouble(f);
      state.plan.remaining=FileReadDouble(f); state.plan.realizedR=FileReadDouble(f);
      state.plan.breakeven=FileReadInteger(f)!=0;
      state.lots=FileReadDouble(f); state.riskCash=FileReadDouble(f);
      for(int i=0;i<(version>=10 ? state.plan.count : 3);i++)
        {
         state.plan.kind[i]=FileReadInteger(f);
         state.plan.price[i]=FileReadDouble(f); state.plan.fraction[i]=FileReadDouble(f);
         state.plan.closed[i]=FileReadDouble(f); state.plan.exitPrice[i]=FileReadDouble(f);
         state.plan.exitTime[i]=(datetime)FileReadLong(f); state.plan.vicinityTime[i]=(datetime)FileReadLong(f);
        }
      state.pendingStage=FileReadInteger(f); state.pendingBefore=FileReadDouble(f);
      state.pendingVolume=FileReadDouble(f); state.pendingOrder=(ulong)FileReadLong(f);
      state.retryAt=(datetime)FileReadLong(f);
      if(version>=2)
        {
         for(int i=0;i<2;i++)
           {
            state.plan.structureClosed[i]=FileReadDouble(f); state.plan.structurePrice[i]=FileReadDouble(f);
            state.plan.structureTime[i]=(datetime)FileReadLong(f);
           }
         state.structureAction=FileReadInteger(f);
        }
      if(version>=3)
        {
         state.plan.protectedSL=FileReadDouble(f); state.plan.extensionCount=FileReadInteger(f);
         state.plan.extensionTime=(datetime)FileReadLong(f);
         int keys=FileReadInteger(f);
         if(keys<0 || keys>1000000 || size!=(ulong)((version>=10 ? MARCO_TP_STATE_BYTES(state.plan.count) : version>=9 ? 676 : (version>=8 ? 604 : (version>=7 ? 452 : (version>=6 ? 448 : (version>=4 ? 436 : 332)))))+keys*2)) { FileClose(f); return false; }
         if(keys>0) state.extension.seen=FileReadString(f,keys);
         if(StringLen(state.extension.seen)!=keys) { FileClose(f); return false; }
        }
      if(version>=4)
        {
         for(int i=0;i<2;i++) state.plan.sequence.seen[i]=(datetime)FileReadLong(f);
         state.plan.sequence.step=FileReadInteger(f); state.plan.sequence.tf=FileReadInteger(f);
         state.plan.sequence.firstEvent=(datetime)FileReadLong(f);
         state.plan.sequence.firstProfit=FileReadInteger(f)!=0;
         state.plan.sequence.pending=FileReadInteger(f)!=0;
         state.plan.sequence.share=FileReadDouble(f); state.plan.sequence.requestedLots=FileReadDouble(f);
         for(int i=0;i<2;i++)
           {
            state.plan.sequence.closed[i]=FileReadDouble(f); state.plan.sequence.price[i]=FileReadDouble(f);
            state.plan.sequence.time[i]=(datetime)FileReadLong(f);
           }
        }
      else
        {
         // Upgrading a running position must not replay old opposing structures.
         state.plan.sequence.seen[0]=TimeCurrent(); state.plan.sequence.seen[1]=TimeCurrent();
         if(state.plan.structureClosed[0]>0 || state.plan.structureClosed[1]>0) state.plan.sequence.step=2;
        }
      if(version>=6)
        { state.plan.reversalEntryEvent=(datetime)FileReadLong(f); state.plan.reversalEntryDone=FileReadInteger(f)!=0; }
      state.plan.reversalEntryTF=version>=7 ? FileReadInteger(f) : (int)PERIOD_M1;
      // Old files never observed intermediate TFs: do not replay their old events.
      for(int i=2;i<MARCO_OPPOSING_TF_SLOTS;i++)
         state.plan.sequence.seen[i]=version>=8 ? (datetime)FileReadLong(f) : TimeCurrent();
      if(version>=9)
        {
         state.plan.giveback.profitBooked=FileReadInteger(f)!=0;
         state.plan.giveback.armed=FileReadInteger(f)!=0;
         state.plan.giveback.done=FileReadInteger(f)!=0;
         state.plan.giveback.pending=FileReadInteger(f)!=0;
         state.plan.giveback.peakR=FileReadDouble(f); state.plan.giveback.lastQuote=FileReadDouble(f);
         state.plan.giveback.closed=FileReadDouble(f); state.plan.giveback.price=FileReadDouble(f);
         state.plan.giveback.quoteTime=(datetime)FileReadLong(f); state.plan.giveback.confirmed=(datetime)FileReadLong(f);
         state.plan.giveback.time=(datetime)FileReadLong(f);
        }
      FileClose(f);
      if(version<9)
        {
         // Check individual deals, not net realized P/L: earlier losses must
         // not hide a later profitable partial when upgrading a running trade.
         if(!HistorySelectByPosition(identifier)) state.plan.giveback.done=true;
         else for(int i=0;i<HistoryDealsTotal();i++)
           {
            ulong deal=HistoryDealGetTicket(i);
            long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
            if((entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY) && HistoryDealGetDouble(deal,DEAL_PROFIT)>0)
               state.plan.giveback.profitBooked=true;
           }
        }
      // Old files retain their frozen plans. Translate only persisted action IDs.
      if(version<10)
        {
         if(state.plan.count<2 || state.plan.count>3) return false;
         int old=state.pendingStage;
         if(old==3) state.pendingStage=MARCO_TP_HALF;
         else if(old==4) state.pendingStage=MARCO_TP_FULL;
         else if(old==5) state.pendingStage=MARCO_TP_SEQUENCE;
         else if(old==6) state.pendingStage=MARCO_TP_SEQUENCE_FULL;
         else if(version>=5 && old>=7 && old<7+state.plan.count) state.pendingStage=MARCO_TP_VICINITY+old-7;
         else if(version>=9 && old==10) state.pendingStage=MARCO_TP_GIVEBACK;
         else if(old!=-1 && (old<0 || old>=state.plan.count)) return false;
        }
      bool valid=state.plan.count>=1 && state.plan.count<=MARCO_TP_CAPACITY && MathAbs(state.plan.direction)==1 && state.lots>0 &&
             (state.pendingStage==-1 || (state.pendingStage>=0 && state.pendingStage<state.plan.count) ||
              state.pendingStage==MARCO_TP_HALF || state.pendingStage==MARCO_TP_FULL ||
              state.pendingStage==MARCO_TP_SEQUENCE || state.pendingStage==MARCO_TP_SEQUENCE_FULL ||
              (state.pendingStage>=MARCO_TP_VICINITY && state.pendingStage<MARCO_TP_VICINITY+state.plan.count) ||
              state.pendingStage==MARCO_TP_GIVEBACK) &&
             state.structureAction>=0 && state.structureAction<=2 && state.plan.sequence.step>=0 && state.plan.sequence.step<=2 &&
             (!state.plan.sequence.pending || (state.plan.sequence.step>0 && state.plan.sequence.share>0 && state.plan.sequence.share<=1));
      return valid && (version>=10 || Save(magic,identifier,state));
     }

   static void Breakeven(CTrade &trade, ulong identifier, const SMarcoLiveTPState &state)
     {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED) ||
         !AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) return;
      ulong ticket=Select(identifier);
      if(ticket==0) return;
      double sl=PositionGetDouble(POSITION_SL);
      string symbol=PositionGetString(POSITION_SYMBOL);
      double grid=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
      if(grid<=0) return;
      // A multi-fill average entry can fall between ticks. Round BE towards profit.
      double desired=CMarcoStagedTP::Stop(state.plan);
      double units=desired/grid;
      double be=NormalizeDouble((state.plan.direction==1 ? MathCeil(units-1e-8) : MathFloor(units+1e-8))*grid,
                                (int)SymbolInfoInteger(symbol,SYMBOL_DIGITS));
      int last=CMarcoStagedTP::LastPending(state.plan);
      double target=last>=0 ? state.plan.price[last] : CMarcoStagedTP::Farthest(state.plan);
      bool moveSL=(state.plan.breakeven || state.plan.protectedSL>0) && (sl<=0 || state.plan.direction*(sl-be)<-1e-9);
      if(!moveSL && MathAbs(PositionGetDouble(POSITION_TP)-target)<1e-9) return;
      // A rejected stops/freeze-level modification remains pending and is retried.
      trade.SetAsyncMode(false);
      bool modified=trade.PositionModify(ticket,moveSL ? be : sl,target);
      if(moveSL && (!modified || trade.ResultRetcode()!=TRADE_RETCODE_DONE))
        {
         // A too-close/frozen SL must not prevent the independent TP extension.
         if(Select(identifier)>0 && MathAbs(PositionGetDouble(POSITION_TP)-target)>1e-9)
            trade.PositionModify(ticket,PositionGetDouble(POSITION_SL),target);
        }
     }

   static void RecordFill(SMarcoLiveTPState &state, int stage, double lots, double price, string symbol)
     {
      if(stage==MARCO_TP_GIVEBACK)
         CMarcoStagedTP::GivebackFill(state.plan,lots,price,TimeCurrent(),state.lots,
                                    SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN));
      else if(stage>=MARCO_TP_VICINITY)
         CMarcoStagedTP::Exit(state.plan,stage-MARCO_TP_VICINITY,lots/state.lots,price,TimeCurrent(),false);
      else if(stage>=MARCO_TP_SEQUENCE)
        {
         CMarcoStagedTP::SequenceFill(state.plan,lots,price,TimeCurrent(),state.lots,
                                    SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN));
        }
      else if(stage>=MARCO_TP_HALF)
        {
         CMarcoStagedTP::StructureExit(state.plan,stage==MARCO_TP_FULL,lots/state.lots,price,TimeCurrent(),
                                      state.lots,SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN));
         if(stage==MARCO_TP_FULL || state.structureAction==1) state.structureAction=0;
        }
      else CMarcoStagedTP::Exit(state.plan,stage,lots/state.lots,price,TimeCurrent());
     }

   static bool Manage(CTrade &trade, long magic, ulong identifier, string symbol,
                      bool useVicinity, double vicinityDistance, ENUM_TIMEFRAMES vicinityTF, int structureAction=0,
                      double fallbackRR=0)
     {
      SMarcoLiveTPState state;
      if(!Load(magic,identifier,state)) return false; // Legacy positions retain legacy handling.
      ulong ticket=Select(identifier);
      if(ticket==0 || PositionGetString(POSITION_SYMBOL)!=symbol || PositionGetInteger(POSITION_MAGIC)!=magic) return false;
      if(structureAction>state.structureAction && (structureAction==2 || state.plan.structureTime[0]==0))
        {
         state.structureAction=structureAction;
         if(!Save(magic,identifier,state)) return false;
        }
      double volume=PositionGetDouble(POSITION_VOLUME);
      double step=SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP);
      if(step<=0) return false;
      MqlTick tick={}; if(!SymbolInfoTick(symbol,tick)) return false;
      double price=state.plan.direction==1 ? tick.bid : tick.ask;
      bool changed=false;
      // Persisted before sending: an uncertain request must never be blindly resent.
      if(state.pendingStage>=0)
        {
         double reduced=state.pendingBefore-volume;
         if(reduced>step*0.1)
           {
            RecordFill(state,state.pendingStage,reduced,price,symbol);
            state.pendingStage=-1; state.pendingOrder=0;
            if(!Save(magic,identifier,state)) return false;
            changed=true;
           }
         else if(state.pendingOrder>0 && HistoryOrderSelect(state.pendingOrder))
           {
            long status=HistoryOrderGetInteger(state.pendingOrder,ORDER_STATE);
            if(status==ORDER_STATE_REJECTED || status==ORDER_STATE_CANCELED || status==ORDER_STATE_EXPIRED)
              {
               state.pendingStage=-1; state.pendingOrder=0; state.retryAt=TimeCurrent()+5;
               if(!Save(magic,identifier,state)) return false;
              }
            else return false;
           }
         else return false;
        }
      Breakeven(trade,identifier,state);
      // Do not allocate another strategy's/manual additions or unexplained reductions.
      if(MathAbs(volume-state.lots*state.plan.remaining)>step*0.1) return changed;
      if(fallbackRR>0 && CMarcoStagedTP::GivebackEligible(state.plan) &&
         (tick.time!=state.plan.giveback.quoteTime || price!=state.plan.giveback.lastQuote))
        {
         CMarcoStagedTP::GivebackTick(state.plan,tick.time,price,fallbackRR,PeriodSeconds(vicinityTF));
         if(!Save(magic,identifier,state)) return changed;
        }
      if(state.plan.giveback.pending && !CMarcoStagedTP::GivebackProfitable(state.plan,price))
        {
         state.plan.giveback.pending=false;
         if(!Save(magic,identifier,state)) return changed;
        }
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED) ||
         !AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) return changed;
      if(TimeCurrent()<state.retryAt) return changed;
      // Broker stop/freeze limits may reject SL=entry. Protect the remainder at
      // market if price crosses the requested protective stop before the server accepts it.
      if(state.structureAction!=2 && (state.plan.breakeven || state.plan.protectedSL>0) &&
         state.plan.direction*(price-CMarcoStagedTP::Stop(state.plan))<=0)
        {
         trade.SetAsyncMode(false);
         if(trade.PositionClose(ticket) && trade.ResultRetcode()==TRADE_RETCODE_DONE)
           {
            CMarcoStagedTP::Exit(state.plan,-1,state.plan.remaining,trade.ResultPrice(),TimeCurrent());
            Save(magic,identifier,state);
            return true;
           }
         state.retryAt=TimeCurrent()+5; Save(magic,identifier,state);
         return changed;
        }
      for(int n=0;n<state.plan.count+1 && state.plan.remaining>1e-9;n++)
        {
         int stage=state.structureAction>0 ? (state.structureAction==2 ? MARCO_TP_FULL : MARCO_TP_HALF) :
                   (state.plan.sequence.pending ? (state.plan.sequence.share>=1 ? MARCO_TP_SEQUENCE_FULL : MARCO_TP_SEQUENCE) : CMarcoStagedTP::Next(state.plan));
         if(stage<0) break;
         bool structural=stage>=MARCO_TP_HALF;
         bool hit=structural;
         bool vicinityExit=false;
         if(!structural) hit=state.plan.direction*(price-state.plan.price[stage])>=0;
         if(!structural && useVicinity && state.plan.direction*(price-state.plan.price[stage])>=-vicinityDistance && state.plan.vicinityTime[stage]==0)
           {
            state.plan.vicinityTime[stage]=TimeCurrent();
            if(!Save(magic,identifier,state)) return changed;
           }
         if(!structural && !hit && useVicinity && state.plan.vicinityTime[stage]>0 && state.plan.direction*(price-state.plan.entry)>0)
           {
            datetime bar=iTime(symbol,vicinityTF,1);
            if(bar>0 && bar+PeriodSeconds(vicinityTF)>state.plan.vicinityTime[stage])
             {
               hit=state.plan.direction*(iClose(symbol,vicinityTF,1)-iOpen(symbol,vicinityTF,1))<0;
               vicinityExit=hit;
             }
           }
         // Existing exits get first refusal on this tick. A winning fill cancels
         // giveback; a losing/BE fill leaves it eligible for the remaining lots.
         if(!hit && CMarcoStagedTP::GivebackReady(state.plan,price,tick.time))
           { stage=MARCO_TP_GIVEBACK; structural=true; hit=true; vicinityExit=false; }
         if(!hit) break;
         ticket=Select(identifier); if(ticket==0) break;
         volume=PositionGetDouble(POSITION_VOLUME);
         double closeLots=volume;
         if(stage==MARCO_TP_GIVEBACK) closeLots=CMarcoStagedTP::HalfLots(volume,step,SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN));
         else if(stage>=MARCO_TP_SEQUENCE)
           {
            if(state.plan.sequence.requestedLots<=0)
               state.plan.sequence.requestedLots=stage==MARCO_TP_SEQUENCE_FULL ? volume : CMarcoStagedTP::PartialLots(volume,state.plan.sequence.share,step,SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN));
            closeLots=state.plan.sequence.requestedLots;
           }
         else if(stage==MARCO_TP_HALF) closeLots=CMarcoStagedTP::HalfLots(volume,step,SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN));
         else if(stage<MARCO_TP_HALF) closeLots=NormalizeDouble(state.lots*(state.plan.fraction[stage]-state.plan.closed[stage]),8);
         if(stage==MARCO_TP_HALF && closeLots<=0)
           {
            PrintFormat("[CHOCH EXIT] %s #%I64u: remaining %.8f lots cannot be halved on broker lot grid; existing exits retained.",symbol,identifier,volume);
            state.plan.structureTime[0]=TimeCurrent(); state.structureAction=0;
            if(!Save(magic,identifier,state)) return changed;
            continue;
           }
         if(stage==MARCO_TP_GIVEBACK && closeLots<=0)
           {
            PrintFormat("[PROFIT GIVEBACK SKIPPED] %s #%I64u: remaining %.8f lots cannot be halved on broker lot grid.",symbol,identifier,volume);
            state.plan.giveback.done=true; state.plan.giveback.pending=false;
            if(!Save(magic,identifier,state)) return changed;
            continue;
           }
         if(stage>=MARCO_TP_SEQUENCE && stage!=MARCO_TP_GIVEBACK && closeLots<=0)
           {
            PrintFormat("[OPPOSING SEQUENCE SKIPPED] %s #%I64u step=%d: requested share cannot fit broker lot grid.",symbol,identifier,state.plan.sequence.step);
            state.plan.sequence.pending=false;
            if(!Save(magic,identifier,state)) return changed;
            continue;
           }
         closeLots=MathMin(closeLots,volume);
         MqlTradeRequest request={}; MqlTradeResult result={}; MqlTradeCheckResult check={};
         request.action=TRADE_ACTION_DEAL; request.position=ticket; request.symbol=symbol; request.magic=magic;
         request.type=state.plan.direction==1 ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
         request.price=price; request.volume=closeLots; request.deviation=10;
         request.type_filling=ORDER_FILLING_FOK;
         request.comment=stage==MARCO_TP_GIVEBACK ? "1R GIVEBACK HALF" : (stage>=MARCO_TP_SEQUENCE ? "OPP SEQ "+IntegerToString(state.plan.sequence.step) :
                         (structural ? (stage==MARCO_TP_FULL ? "CHOCH FULL" : "CHOCH HALF") : "MTP"+IntegerToString(stage)));
         if(!OrderCheck(request,check) || (check.retcode!=TRADE_RETCODE_DONE && check.retcode!=0))
           { state.retryAt=TimeCurrent()+5; Save(magic,identifier,state); break; }
         state.pendingStage=vicinityExit ? stage+MARCO_TP_VICINITY : stage;
         state.pendingBefore=volume; state.pendingVolume=closeLots; state.pendingOrder=0;
         if(!Save(magic,identifier,state)) break;
         if(stage==MARCO_TP_GIVEBACK)
           {
            // OrderCheck/persistence may take time. Recheck the executable side
            // immediately before submission, without changing other exit rules.
            MqlTick executionTick={};
            bool quoted=SymbolInfoTick(symbol,executionTick);
            double executionPrice=state.plan.direction==1 ? executionTick.bid : executionTick.ask;
            if(!quoted || !CMarcoStagedTP::GivebackReady(state.plan,executionPrice,executionTick.time))
              {
               state.pendingStage=-1; state.pendingOrder=0;
               Save(magic,identifier,state);
               break;
              }
            request.price=executionPrice;
           }
         trade.SetAsyncMode(false);
         bool sent=trade.OrderSend(request,result);
         state.pendingOrder=result.order;
         if(result.retcode==TRADE_RETCODE_DONE && result.volume>0)
           {
            RecordFill(state,state.pendingStage,result.volume,result.price,symbol);
            state.pendingStage=-1; state.pendingOrder=0;
            if(stage==MARCO_TP_GIVEBACK)
               PrintFormat("[PROFIT GIVEBACK FILLED] %s #%I64u: peak=%.8fR confirmed=%I64d closed=%.8f price=%.8f remaining=%.8f",
                           symbol,identifier,state.plan.giveback.peakR,(long)state.plan.giveback.confirmed,
                           result.volume,result.price,state.lots*state.plan.remaining);
            else if(stage>=MARCO_TP_SEQUENCE)
               PrintFormat("[OPPOSING SEQUENCE FILLED] %s #%I64u step=%d: closed %.8f lots at %.8f remaining=%.8f",
                           symbol,identifier,state.plan.sequence.step,result.volume,result.price,state.lots*state.plan.remaining);
            else if(structural)
               PrintFormat("[CHOCH EXIT FILLED] %s #%I64u %s: closed %.8f lots at %.8f",symbol,identifier,stage==MARCO_TP_FULL ? "FULL" : "HALF + BE",result.volume,result.price);
            else
               PrintFormat("[PARTIAL TP] %s #%I64u %s: closed %.8f lots of original %.8f; stop=%.8f BE_requested=%s",
                           symbol,identifier,CMarcoStagedTP::Name(state.plan.kind[stage]),result.volume,state.lots,
                           CMarcoStagedTP::Stop(state.plan),state.plan.breakeven ? "true" : "false");
            changed=true;
           }
         else if(result.retcode!=TRADE_RETCODE_PLACED && result.retcode!=TRADE_RETCODE_TIMEOUT &&
                 result.retcode!=TRADE_RETCODE_CONNECTION && result.retcode!=TRADE_RETCODE_DONE_PARTIAL && result.retcode!=0)
           { state.pendingStage=-1; state.pendingOrder=0; state.retryAt=TimeCurrent()+5; }
         if(state.pendingStage>=0)
            PrintFormat("[TP EXIT PENDING] %s #%I64u: code=%u order=%I64u; waiting for broker confirmation before another close.",
                        symbol,identifier,result.retcode,result.order);
         if(!Save(magic,identifier,state)) return changed;
         Breakeven(trade,identifier,state);
         if(state.pendingStage>=0 || !sent || result.retcode!=TRADE_RETCODE_DONE) break;
        }
      return changed;
     }
  };
#endif
