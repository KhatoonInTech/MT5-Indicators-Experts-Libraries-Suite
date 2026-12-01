// Gold indicator only: freeze the actual execution candle's range at the fill.
#ifndef GOLD_DEVANCI_ENTRY_CANDLE_SL_MQH
#define GOLD_DEVANCI_ENTRY_CANDLE_SL_MQH
#include <Custom\Marcotrades\symbol_units.mqh>
class CGoldEntryCandleSL
  {
private:
   static double percent;
   static bool configured;
public:
   static bool Configure(double value)
     {
      configured=MathIsValidNumber(value) && value>=0.0 && value<100.0;
      percent=value;
      if(!configured) Print("[GOLD SL] InpSLBufferPercent must be finite and in [0,100).");
      return configured;
     }
   static bool SweepStop(string symbol,bool buy,double entry,double protectedPivot,double &stop)
     {
      stop=0;
      if(!configured || !MathIsValidNumber(entry) || entry<=0 ||
         !MathIsValidNumber(protectedPivot) || protectedPivot<=0) return false;
      // Sweep entries always use InpSLBufferPercent, independent of the normal
      // IND stop location/mode. Preserve the input's % of entry-price units.
      double buffer=entry*(percent/100.0);
      if(!MathIsValidNumber(buffer) || (percent>0 && buffer<=0)) return false;
      double raw=buy ? protectedPivot-buffer : protectedPivot+buffer;
      if(buffer>0 && raw==protectedPivot) return false;
      if(!CMarcoSymbolUnits::StopPrice(symbol,raw,buy,stop)) return false;
      return (buy ? stop<entry : stop>entry) &&
             (buffer==0 || (buy ? stop<protectedPivot : stop>protectedPivot));
     }
   static bool RangeAtFill(bool buy,double open,double high,double low,double close,
                           double fill,bool intrabar,double &knownLow,double &knownHigh)
     {
      knownLow=0; knownHigh=0;
      if(!MathIsValidNumber(open) || open<=0 || !MathIsValidNumber(fill) || fill<=0) return false;
      // At the opening tick the candle has no earlier range. Do not read its future H/L.
      if(!intrabar)
        {
         if(fill!=open) return false;
         knownLow=open; knownHigh=open; return true;
        }
      if(!MathIsValidNumber(high) || !MathIsValidNumber(low) || !MathIsValidNumber(close) ||
         low<=0 || low>MathMin(open,close) || high<MathMax(open,close) || fill<low || fill>high ||
         (buy ? fill<=open : fill>=open)) return false;
      // Match the existing simulator path: bullish O-L-H-C; bearish O-H-L-C.
      // Include only extremes visited BEFORE the entry-level crossing.
      knownLow=MathMin(open,fill); knownHigh=MathMax(open,fill);
      if(buy && close>=open) knownLow=low;
      else if(!buy && close<open) knownHigh=high;
      return true;
     }
   static bool Stop(string symbol,bool buy,double entry,double open,double high,double low,double close,
                    double fill,bool intrabar,double &reference,double &buffer,double &stop)
     {
      reference=0; buffer=0; stop=0;
      double knownLow=0,knownHigh=0;
      if(!configured || !MathIsValidNumber(entry) || entry<=0 ||
         !RangeAtFill(buy,open,high,low,close,fill,intrabar,knownLow,knownHigh)) return false;
      reference=buy ? knownLow : knownHigh;
      buffer=entry*(percent/100.0);
      if(!MathIsValidNumber(buffer) || (percent>0 && buffer<=0)) return false;
      double raw=buy ? reference-buffer : reference+buffer;
      if(buffer>0 && raw==reference) return false;
      if(!CMarcoSymbolUnits::StopPrice(symbol,raw,buy,stop)) return false;
      return (buy ? stop<entry : stop>entry) &&
             (buffer==0 || (buy ? stop<reference : stop>reference));
     }
  };
double CGoldEntryCandleSL::percent=0.0;
bool CGoldEntryCandleSL::configured=false;
#endif
