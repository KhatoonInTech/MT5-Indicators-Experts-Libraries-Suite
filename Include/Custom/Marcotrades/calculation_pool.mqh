#ifndef MARCO_CALCULATION_POOL_MQH
#define MARCO_CALCULATION_POOL_MQH
#include <Custom\Marcotrades\calculation_context.mqh>
// Each program owns this pool. Its lifetime is ONE processing callback: history
// corrections, changing anchors and different replay sessions cannot reuse stale
// candles. Returned arrays are copies; consumers cannot modify the cached data.
class CMarcoCalculationPool
  {
private:
   CMarcoCalculationContext *contexts[];
   string barSymbols[];
   ENUM_TIMEFRAMES barTFs[];
   datetime barTimes[];
public:
   ulong reads,hits;
   CMarcoCalculationPool() { reads=0; hits=0; }
   ~CMarcoCalculationPool() { Clear(); }
   void Clear()
     {
      for(int i=0;i<ArraySize(contexts);i++) delete contexts[i];
      ArrayResize(contexts,0); ArrayResize(barSymbols,0); ArrayResize(barTFs,0); ArrayResize(barTimes,0);
     }
   void BeginCycle() { Clear(); }
   datetime BarTime(string symbol,ENUM_TIMEFRAMES tf)
     {
      for(int i=0;i<ArraySize(barSymbols);i++) if(barSymbols[i]==symbol && barTFs[i]==tf) return barTimes[i];
      datetime value=iTime(symbol,tf,0);
      if(value<=0) return value; // Never cache unavailable history.
      int n=ArraySize(barSymbols);
      ArrayResize(barSymbols,n+1,32); ArrayResize(barTFs,n+1,32); ArrayResize(barTimes,n+1,32);
      barSymbols[n]=symbol; barTFs[n]=tf; barTimes[n]=value;
      return value;
     }
   int Rates(string symbol,ENUM_TIMEFRAMES tf,datetime from,datetime through,MqlRates &result[])
     {
      for(int i=0;i<ArraySize(contexts);i++)
        {
         CMarcoCalculationContext *c=contexts[i];
         if(c.symbol==symbol && c.tf==tf && c.from==from && c.through==through)
           { hits++; ArrayResize(result,ArraySize(c.rates)); ArrayCopy(result,c.rates); return ArraySize(result); }
        }
      reads++;
      int count=CopyRates(symbol,tf,from,through,result);
      if(count<=0 || !SeriesInfoInteger(symbol,tf,SERIES_SYNCHRONIZED)) return count;
      int n=ArraySize(contexts); ArrayResize(contexts,n+1,32);
      CMarcoCalculationContext *c=new CMarcoCalculationContext();
      c.symbol=symbol; c.tf=tf; c.from=from; c.through=through; ArrayCopy(c.rates,result);
      contexts[n]=c;
      return count;
     }
   int Columns(string symbol,ENUM_TIMEFRAMES tf,datetime from,datetime through,
               datetime &times[],double &opens[],double &highs[],double &lows[],double &closes[],long &volumes[])
     {
      MqlRates rates[];
      int count=Rates(symbol,tf,from,through,rates);
      if(count<=0) return count;
      ArrayResize(times,count); ArrayResize(opens,count); ArrayResize(highs,count);
      ArrayResize(lows,count); ArrayResize(closes,count); ArrayResize(volumes,count);
      for(int i=0;i<count;i++)
        { times[i]=rates[i].time; opens[i]=rates[i].open; highs[i]=rates[i].high;
          lows[i]=rates[i].low; closes[i]=rates[i].close; volumes[i]=rates[i].tick_volume; }
      return count;
     }
  };
CMarcoCalculationPool g_marcoCalculations;
#endif
