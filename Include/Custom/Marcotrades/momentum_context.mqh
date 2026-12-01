#ifndef MARCO_MOMENTUM_CONTEXT_MQH
#define MARCO_MOMENTUM_CONTEXT_MQH
#include <Custom\Marcotrades\calculation_pool.mqh>
#include <Custom\Marcotrades\raw_exit_context.mqh>
#include <Custom\Marcotrades\history_context.mqh>

// Independent, closed-bar-only observers for the TFs strictly between M1 and
// the setup TF. Existing setup/M1 engines retain ownership of their histories.
class CMarcoMomentumContext
  {
private:
   CMarketStructure *ms;
   CDemandSupplyLogic *ds;
   CSwingPOILogic *sp;
   COrderBlockLogic *ob;
   CFlipZoneLogic *fz;
   CBreakerBlockLogic *bb;
   CInducementLogic *ind;
   CLiquidityBlockLogic *lbs;
   datetime times[], start, sessionStart, checkedThrough;
   double opens[], highs[], lows[], closes[], pip;
   string symbol;
public:
   ENUM_TIMEFRAMES tf;
   ZigZag *zz;
   CTradeRejectionHistory history;
   CMarcoMomentumContext()
     { zz=NULL; ms=NULL; ds=NULL; sp=NULL; ob=NULL; fz=NULL; bb=NULL; ind=NULL; lbs=NULL; checkedThrough=0; }
   ~CMarcoMomentumContext()
     {
      if(lbs!=NULL) delete lbs; if(ind!=NULL) delete ind; if(bb!=NULL) delete bb;
      if(fz!=NULL) delete fz; if(ob!=NULL) delete ob; if(sp!=NULL) delete sp;
      if(ds!=NULL) delete ds; if(ms!=NULL) delete ms; if(zz!=NULL) delete zz;
     }
   void Init(string sym,ENUM_TIMEFRAMES frame,datetime from,datetime session,double pipSize,
             double deviation,int depth,string difference,bool sweeps,bool postInd,int touches,double proximity,
             bool strictOrigin,bool merge,double tolerance,bool expand,bool checkDS,bool checkOB,bool checkSP,bool checkFZ,bool checkBB)
     {
      symbol=sym; tf=frame; start=from; sessionStart=session; pip=pipSize;
      Settings *settings=new Settings(deviation,depth,clrNONE,true,false,false,false,difference);
      settings.draw=false; zz=newInstance(settings); zz.zoneStartTime=session;
      ms=new CMarketStructure(); ms.Init(false,false,tf);
      ds=new CDemandSupplyLogic(); sp=new CSwingPOILogic(); ob=new COrderBlockLogic();
      fz=new CFlipZoneLogic(); bb=new CBreakerBlockLogic(); ind=new CInducementLogic();
      ind.Init(touches,proximity,checkDS,checkOB,checkSP,checkFZ,checkBB,strictOrigin,merge,tolerance,expand);
      lbs=new CLiquidityBlockLogic(); lbs.Init(sweeps,postInd,SymbolInfoDouble(symbol,SYMBOL_POINT));
     }
   bool Advance(datetime now)
     {
      int seconds=PeriodSeconds(tf);
      datetime through=now-now%seconds;
      if(through<=checkedThrough) return true;
      int n=ArraySize(times);
      datetime from=n>0 ? times[n-1]+seconds : start;
      if(from>=through) return true;
      MqlRates rates[];
      int count=g_marcoCalculations.Rates(symbol,tf,from,through-1,rates);
      // Missing history must not silently remove a timeframe from qualification.
      if(count<0 || !SeriesInfoInteger(symbol,tf,SERIES_SYNCHRONIZED) || (count==0 && n==0)) return false;
      if(n==0 && count>0 && !CMarcoHistoryContext::HasPriorContext(rates[0].time,sessionStart)) return false;
      for(int r=0;r<count;r++)
        {
         if(rates[r].time+seconds>now) break;
         int i=ArraySize(times);
         if(i>0 && rates[r].time<=times[i-1]) continue;
         ArrayResize(times,i+1,2048); ArrayResize(opens,i+1,2048); ArrayResize(highs,i+1,2048);
         ArrayResize(lows,i+1,2048); ArrayResize(closes,i+1,2048);
         times[i]=rates[r].time; opens[i]=rates[r].open; highs[i]=rates[r].high;
         lows[i]=rates[r].low; closes[i]=rates[r].close;
         zz.update(highs[i],lows[i],times[i],rates[r].tick_volume,i,true,false);
         ms.Update(i,times,highs,lows,closes,zz);
         ds.DetectPOIs(i,times,highs,lows,zz); ds.UpdateMitigation(closes[i]);
         sp.DetectPOIs(i,times,highs,lows,zz); sp.UpdateMitigation(closes[i]);
         ob.DetectPOIs(i,times,highs,lows,zz); ob.UpdateMitigation(closes[i]);
         fz.DetectFlipZones(i,times,highs,lows,closes,zz,ms,ds); fz.UpdateMitigation(closes[i]);
         bb.DetectBreakers(zz,ds,sp,ob,fz); bb.UpdateMitigation(highs[i],lows[i],times[i]);
         ind.Process(i,times,opens,highs,lows,closes,zz,ms,ds,sp,ob,fz,bb,pip);
         lbs.Process(i,times,highs,lows,ms,sp,ind,zz);
         CMarcoRawExitHistory::Capture(ms,lbs,times[i]+seconds,history,ind);
        }
      checkedThrough=through;
      return true;
     }
  };

class CMarcoMomentumContexts
  {
private:
   CMarcoMomentumContext *contexts[];
public:
   bool initialized;
   CMarcoMomentumContexts() { initialized=false; }
   ~CMarcoMomentumContexts() { Clear(); }
   void Clear()
     { for(int i=0;i<ArraySize(contexts);i++) delete contexts[i]; ArrayResize(contexts,0); initialized=false; }
   int Count() { return ArraySize(contexts); }
   CMarcoMomentumContext *At(int i) { return i>=0 && i<Count() ? contexts[i] : NULL; }
   CMarcoMomentumContext *Find(ENUM_TIMEFRAMES tf)
     { for(int i=0;i<Count();i++) if(contexts[i].tf==tf) return contexts[i]; return NULL; }
   static void Timeframes(ENUM_TIMEFRAMES &result[],ENUM_TIMEFRAMES setupTF,ENUM_TIMEFRAMES entryTF=PERIOD_M1)
     {
      ArrayResize(result,0);
      ENUM_TIMEFRAMES frames[]={PERIOD_M2,PERIOD_M3,PERIOD_M4,PERIOD_M5,PERIOD_M6,PERIOD_M10,PERIOD_M12,
         PERIOD_M15,PERIOD_M20,PERIOD_M30,PERIOD_H1,PERIOD_H2,PERIOD_H3,PERIOD_H4,PERIOD_H6,PERIOD_H8,PERIOD_H12,PERIOD_D1,PERIOD_W1};
      for(int i=0;i<ArraySize(frames);i++)
        {
         if(PeriodSeconds(frames[i])>=MathMax(PeriodSeconds(setupTF),PeriodSeconds(entryTF))) break;
         if(PeriodSeconds(frames[i])<=MathMin(PeriodSeconds(setupTF),PeriodSeconds(entryTF))) continue;
         int n=ArraySize(result); ArrayResize(result,n+1); result[n]=frames[i];
        }
     }
   void Init(string symbol,ENUM_TIMEFRAMES setupTF,datetime from,datetime session,double pip,
             double deviation,int depth,string difference,bool sweeps,bool postInd,int touches,double proximity,
             bool strictOrigin,bool merge,double tolerance,bool expand,bool checkDS,bool checkOB,bool checkSP,bool checkFZ,bool checkBB,ENUM_TIMEFRAMES entryTF=PERIOD_M1)
     {
      Clear();
      ENUM_TIMEFRAMES frames[]; Timeframes(frames,setupTF,entryTF);
      for(int i=0;i<ArraySize(frames);i++)
        {
         CMarcoMomentumContext *context=new CMarcoMomentumContext();
         context.Init(symbol,frames[i],from,session,pip,deviation,depth,difference,sweeps,postInd,touches,proximity,
                      strictOrigin,merge,tolerance,expand,checkDS,checkOB,checkSP,checkFZ,checkBB);
         int n=Count(); ArrayResize(contexts,n+1); contexts[n]=context;
        }
      initialized=true;
     }
   bool Advance(datetime now)
     {
      if(!initialized) return false;
      bool ready=true;
      for(int i=0;i<Count();i++) if(!contexts[i].Advance(now)) ready=false;
      return ready;
     }
  };
#endif
