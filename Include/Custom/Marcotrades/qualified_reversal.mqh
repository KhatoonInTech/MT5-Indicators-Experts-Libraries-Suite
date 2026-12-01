#ifndef MARCO_QUALIFIED_REVERSAL_MQH
#define MARCO_QUALIFIED_REVERSAL_MQH
#include <Custom\Marcotrades\staged_tp_live.mqh>
#include <Custom\Marcotrades\trade_rejection.mqh>

// Called only after the candidate has passed its complete entry checks.
class CMarcoQualifiedReversal
  {
public:
   static bool Pending(string symbol,long magic)
     {
      for(int i=PositionsTotal()-1;i>=0;i--)
        {
         if(PositionGetTicket(i)==0 || PositionGetString(POSITION_SYMBOL)!=symbol ||
            PositionGetInteger(POSITION_MAGIC)!=magic) continue;
         SMarcoLiveTPState state;
         if(CMarcoLiveStagedTP::Load(magic,(ulong)PositionGetInteger(POSITION_IDENTIFIER),state) && state.pendingStage==MARCO_TP_FULL) return true;
        }
      return false;
     }

   static bool Ready(string symbol,long magic,bool buy,const MqlTick &quote,bool &found)
     {
      found=false;
      for(int i=PositionsTotal()-1;i>=0;i--)
        {
         if(PositionGetTicket(i)==0) return false;
         if(PositionGetString(POSITION_SYMBOL)!=symbol) continue;
         int direction=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? 1 : -1;
         if(direction==(buy ? 1 : -1)) continue;
         found=true;
         if(PositionGetInteger(POSITION_MAGIC)!=magic ||
            !CTradeRejection::LosingPosition(direction,PositionGetDouble(POSITION_PRICE_OPEN),quote.bid,quote.ask)) return false;
         ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
         double volume=PositionGetDouble(POSITION_VOLUME),step=SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP);
         SMarcoLiveTPState state;
         // A persisted owned plan is required. Do not race another pending exit.
         if(step<=0 || !CMarcoLiveStagedTP::Load(magic,identifier,state) ||
            state.pendingStage>=0 || state.structureAction!=0 || state.plan.sequence.pending ||
            MathAbs(volume-state.lots*state.plan.remaining)>step*0.1) return false;
        }
      return true;
     }

   static bool Close(CTrade &trade,string symbol,long magic,bool buy,bool &pending)
     {
      pending=false;
      MqlTick quote={}; bool found=false;
      if(!SymbolInfoTick(symbol,quote) || !Ready(symbol,magic,buy,quote,found)) return false;
      for(int i=PositionsTotal()-1;i>=0;i--)
        {
         // Recheck the whole set before each close: never close the profitable
         // member of a group, or leave a foreign position to be hedged afterwards.
         if(!SymbolInfoTick(symbol,quote) || !Ready(symbol,magic,buy,quote,found)) return false;
         ulong ticket=PositionGetTicket(i);
         if(ticket==0) return false;
         if(PositionGetString(POSITION_SYMBOL)!=symbol) continue;
         int direction=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? 1 : -1;
         if(direction==(buy ? 1 : -1)) continue;
         ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
         double volume=PositionGetDouble(POSITION_VOLUME);
         SMarcoLiveTPState state;
         if(!CMarcoLiveStagedTP::Load(magic,identifier,state)) return false;
         if(TimeCurrent()<state.retryAt) return false;
         MqlTradeRequest request={}; MqlTradeResult result={}; MqlTradeCheckResult check={};
         request.action=TRADE_ACTION_DEAL; request.position=ticket; request.symbol=symbol; request.magic=magic;
         request.type=direction==1 ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
         request.price=direction==1 ? quote.bid : quote.ask; request.volume=volume;
         request.deviation=10; request.type_filling=ORDER_FILLING_FOK; request.comment="QUALIFIED LB REVERSE";
         if(!OrderCheck(request,check) || (check.retcode!=0 && check.retcode!=TRADE_RETCODE_DONE)) return false;
         if(!SymbolInfoTick(symbol,quote) || !Ready(symbol,magic,buy,quote,found)) return false;
         request.price=direction==1 ? quote.bid : quote.ask;
         // Reuse the durable full-close ledger, without arming a future forced close.
         state.pendingStage=MARCO_TP_FULL; state.pendingBefore=volume; state.pendingVolume=volume; state.pendingOrder=0;
         if(!CMarcoLiveStagedTP::Save(magic,identifier,state)) return false;
         trade.SetAsyncMode(false);
         bool sent=trade.OrderSend(request,result);
         state.pendingOrder=result.order;
         if(result.retcode==TRADE_RETCODE_DONE && result.volume>0 && result.price>0)
           {
            CMarcoLiveStagedTP::RecordFill(state,MARCO_TP_FULL,result.volume,result.price,symbol);
            state.pendingStage=-1; state.pendingOrder=0;
           }
         else if(result.retcode!=TRADE_RETCODE_PLACED && result.retcode!=TRADE_RETCODE_TIMEOUT &&
                 result.retcode!=TRADE_RETCODE_CONNECTION && result.retcode!=TRADE_RETCODE_DONE_PARTIAL && result.retcode!=0)
           { state.pendingStage=-1; state.pendingOrder=0; state.retryAt=TimeCurrent()+5; }
         if(!CMarcoLiveStagedTP::Save(magic,identifier,state)) return false;
         PrintFormat("[QUALIFIED LB REPLACEMENT CLOSE] %s position=%I64u candidate=%s sent=%s code=%u volume=%.8f",
                     symbol,identifier,buy ? "BUY" : "SELL",sent ? "true" : "false",result.retcode,result.volume);
         if(CMarcoLiveStagedTP::Select(identifier)!=0)
           { pending=state.pendingStage>=0 || result.retcode==TRADE_RETCODE_DONE; return false; }
        }
      if(!SymbolInfoTick(symbol,quote) || !Ready(symbol,magic,buy,quote,found)) return false;
      return !found;
     }
  };
#endif
