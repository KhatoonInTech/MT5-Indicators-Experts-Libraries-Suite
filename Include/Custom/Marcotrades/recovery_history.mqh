#ifndef MARCO_RECOVERY_HISTORY_MQH
#define MARCO_RECOVERY_HISTORY_MQH
// Worker-only tail refresh. Re-read the last (possibly forming) bar, not the day.
class CMarcoRecoveryHistory { public:
 static bool Columns(string symbol,ENUM_TIMEFRAMES tf,datetime through,int &count,
  datetime &times[],double &opens[],double &highs[],double &lows[],double &closes[],long &volumes[]) {
  if(count<1)return false;MqlRates tail[];
  int copied=CopyRates(symbol,tf,times[count-1],through,tail);
  if(copied<1 || tail[0].time!=times[count-1] || !SeriesInfoInteger(symbol,tf,SERIES_SYNCHRONIZED))return false;
  int start=count-1;count=start+copied;
  ArrayResize(times,count,2048);ArrayResize(opens,count,2048);ArrayResize(highs,count,2048);
  ArrayResize(lows,count,2048);ArrayResize(closes,count,2048);ArrayResize(volumes,count,2048);
  for(int i=0;i<copied;i++){int j=start+i;times[j]=tail[i].time;opens[j]=tail[i].open;highs[j]=tail[i].high;
   lows[j]=tail[i].low;closes[j]=tail[i].close;volumes[j]=tail[i].tick_volume;}
  return true;
 }
 static bool Rates(string symbol,datetime through,int &count,MqlRates &rates[],ENUM_TIMEFRAMES tf=PERIOD_M1) {
  if(count<1)return false;MqlRates tail[];int copied=CopyRates(symbol,tf,rates[count-1].time,through,tail);
  if(copied<1 || tail[0].time!=rates[count-1].time)return false;
  int start=count-1;count=start+copied;ArrayResize(rates,count,2048);ArrayCopy(rates,tail,start);return true;
 }
};
#endif
