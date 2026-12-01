#ifndef MARCO_CALCULATION_CONTEXT_MQH
#define MARCO_CALCULATION_CONTEXT_MQH
// Candle transport only. Market engines and trade-specific mutable state remain
// private until their complete state can pass recorded-replay equivalence tests.
class CMarcoCalculationContext
  {
public:
   string symbol;
   ENUM_TIMEFRAMES tf;
   datetime from, through;
   MqlRates rates[];
  };

// Sorted identities: deterministic lookup, with no hash collisions.
class CMarcoStringIndex
  {
private:
   string keys[];
   int Lower(string key)
     {
      int lo=0,hi=ArraySize(keys);
      while(lo<hi) { int mid=(lo+hi)/2; if(StringCompare(keys[mid],key)<0) lo=mid+1; else hi=mid; }
      return lo;
     }
public:
   void Clear() { ArrayResize(keys,0); }
   bool Contains(string key) { int at=Lower(key); return at<ArraySize(keys) && keys[at]==key; }
   void Add(string key)
     {
      int at=Lower(key),n=ArraySize(keys);
      if(at<n && keys[at]==key) return;
      ArrayResize(keys,n+1,128);
      for(int i=n;i>at;i--) keys[i]=keys[i-1];
      keys[at]=key;
     }
  };
#endif
