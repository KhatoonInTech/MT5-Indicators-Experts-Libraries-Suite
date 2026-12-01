#include <algorithm>
#include <cassert>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <map>
#include <string>
#include <vector>
using string=std::string;
using datetime=long long;
using ulong=unsigned long long;
using ENUM_TIMEFRAMES=int;
template<class T> void ZeroMemory(T &v){ v=T{}; }
bool MathIsValidNumber(double v){return std::isfinite(v);}
double MathAbs(double v){return std::abs(v);}
double MathMin(double a,double b){return std::min(a,b);}
double MathMax(double a,double b){return std::max(a,b);}
double MathFloor(double v){return std::floor(v);}
double MathCeil(double v){return std::ceil(v);}
double NormalizeDouble(double v,int d){double n=std::pow(10.,d);return std::round(v*n)/n;}
string IntegerToString(long long n){return std::to_string(n);}
int StringLen(const string&s){return int(s.size());}
int StringFind(const string&s,const string&needle){auto pos=s.find(needle);return pos==string::npos?-1:int(pos);}
int StringGetCharacter(const string&s,int i){return (unsigned char)s.at(i);}
enum {FILE_WRITE=1,FILE_BIN=2,FILE_READ=4,FILE_REWRITE=8,FILE_UNICODE=16,INVALID_HANDLE=-1,
 ACCOUNT_LOGIN=10,POSITION_IDENTIFIER,POSITION_SL,POSITION_TP,POSITION_SYMBOL,POSITION_MAGIC,
 POSITION_VOLUME,SYMBOL_VOLUME_STEP,SYMBOL_VOLUME_MIN,SYMBOL_TRADE_TICK_SIZE,SYMBOL_DIGITS,TERMINAL_TRADE_ALLOWED,MQL_TRADE_ALLOWED,
 ACCOUNT_TRADE_ALLOWED,ACCOUNT_TRADE_EXPERT,ORDER_STATE,ORDER_STATE_REJECTED,
 ORDER_STATE_CANCELED,ORDER_STATE_EXPIRED,TRADE_ACTION_DEAL,ORDER_TYPE_SELL,ORDER_TYPE_BUY,
 ORDER_FILLING_FOK,TRADE_RETCODE_DONE=100,TRADE_RETCODE_PLACED,TRADE_RETCODE_TIMEOUT,
 TRADE_RETCODE_CONNECTION,TRADE_RETCODE_DONE_PARTIAL,TRADE_RETCODE_REJECT};
struct MqlTick {double bid,ask; datetime time;};
struct MqlTradeRequest {int action,type,type_filling,deviation; ulong position; long long magic; string symbol,comment; double price,volume;};
struct MqlTradeResult {ulong order; int retcode; double volume,price;};
struct MqlTradeCheckResult {int retcode;};
std::map<string,std::vector<char>> files;
struct Handle {string path; size_t offset;};
std::map<int,Handle> handles; int nextHandle=0;
bool FolderCreate(const string&){return true;}
int FileOpen(const string& path,int flags){
 if((flags&FILE_READ)&&!files.count(path))return INVALID_HANDLE;
 if(flags&FILE_WRITE)files[path].clear();
 handles[++nextHandle]={path,0};return nextHandle;
}
template<class T> void put(int f,T v){auto &h=handles.at(f);auto &b=files[h.path];size_t end=h.offset+sizeof v;b.resize(end);std::memcpy(b.data()+h.offset,&v,sizeof v);h.offset=end;}
template<class T> T get(int f){auto &h=handles.at(f);auto &b=files.at(h.path);assert(h.offset+sizeof(T)<=b.size());T v;std::memcpy(&v,b.data()+h.offset,sizeof v);h.offset+=sizeof v;return v;}
void FileWriteInteger(int f,int v){put<int32_t>(f,v);}
void FileWriteDouble(int f,double v){put(f,v);}
void FileWriteLong(int f,long long v){put<int64_t>(f,v);}
int FileReadInteger(int f){return get<int32_t>(f);}
double FileReadDouble(int f){return get<double>(f);}
long long FileReadLong(int f){return get<int64_t>(f);}
size_t FileTell(int f){return handles.at(f).offset;}
size_t FileSize(int f){return files.at(handles.at(f).path).size();}
unsigned int FileWriteString(int f,const string&s,int n){for(int i=0;i<n;i++)put<uint16_t>(f,(uint16_t)(unsigned char)s.at(i));return n*2;}
string FileReadString(int f,int n){string s;for(int i=0;i<n;i++)s+=(char)get<uint16_t>(f);return s;}
void FileFlush(int){}
void FileClose(int f){handles.erase(f);}
bool FileMove(const string&a,int,const string&b,int){files[b]=files.at(a);files.erase(a);return true;}
double volume=4,sl=90,tp=130,bid=100,ask=100,step=0.01;
ulong identifier=6000000000ULL,ticket=7000000000ULL;
long long magic=77;
int sends=0,mode=0; bool modifyAllowed=true,enabled=true,rejectSLOnly=false;
double givebackQuoteAfterCheck=0;
datetime clockNow=1000; MqlTradeRequest pending{};
int PositionsTotal(){return volume>0?1:0;}
ulong PositionGetTicket(int){return ticket;}
long long PositionGetInteger(int p){return p==POSITION_IDENTIFIER?identifier:magic;}
double PositionGetDouble(int p){return p==POSITION_SL?sl:(p==POSITION_TP?tp:volume);}
string PositionGetString(int){return "TEST";}
double SymbolInfoDouble(const string&,int){return step;}
long long SymbolInfoInteger(const string&,int){return 2;}
bool SymbolInfoTick(const string&,MqlTick&t){t.bid=bid;t.ask=ask;t.time=clockNow;return true;}
long long AccountInfoInteger(int p){return p==ACCOUNT_LOGIN?42:enabled;}
bool TerminalInfoInteger(int){return enabled;}
bool MQLInfoInteger(int){return enabled;}
datetime TimeCurrent(){return clockNow;}
enum {DEAL_ENTRY=200,DEAL_ENTRY_OUT,DEAL_ENTRY_OUT_BY,DEAL_PROFIT};
bool HistorySelectByPosition(ulong){return true;}
int HistoryDealsTotal(){return 0;}
ulong HistoryDealGetTicket(int){return 0;}
long long HistoryDealGetInteger(ulong,int){return 0;}
double HistoryDealGetDouble(ulong,int){return 0;}
bool HistoryOrderSelect(ulong){return false;}
long long HistoryOrderGetInteger(ulong,int){return ORDER_STATE_REJECTED;}
datetime iTime(const string&,int,int){return 900;}
int PeriodSeconds(int tf){return tf*60;}
double iOpen(const string&,int,int){return 110;}
double iClose(const string&,int,int){return 109;}
template<class...T> void PrintFormat(const char*,T...){}
bool OrderCheck(const MqlTradeRequest&r,MqlTradeCheckResult&c){
 if(r.comment=="1R GIVEBACK HALF" && givebackQuoteAfterCheck>0){bid=ask=givebackQuoteAfterCheck;givebackQuoteAfterCheck=0;}
 bool valid=r.volume>0&&r.volume<=volume+1e-9&&std::abs(r.volume/step-std::round(r.volume/step))<1e-7;
 c.retcode=valid?TRADE_RETCODE_DONE:TRADE_RETCODE_REJECT;return valid;
}
struct CTrade {
 int last=0; double lastPrice=0;
 void SetAsyncMode(bool){}
 bool PositionModify(ulong t,double stop,double target){assert(t==ticket);bool allowed=modifyAllowed && !(rejectSLOnly && std::abs(stop-sl)>1e-9);if(allowed){sl=stop;tp=target;}last=allowed?TRADE_RETCODE_DONE:TRADE_RETCODE_REJECT;return allowed;}
 bool PositionClose(ulong t){assert(t==ticket);lastPrice=bid;volume=0;last=TRADE_RETCODE_DONE;return true;}
 int ResultRetcode(){return last;}
 double ResultPrice(){return lastPrice;}
 bool OrderSend(const MqlTradeRequest&r,MqlTradeResult&out){
   assert(r.position==ticket);assert(r.magic==magic);assert(r.volume<=volume+1e-9);sends++;
   out.order=8000000000ULL+sends;out.price=r.price;
   if(mode==1){out.retcode=TRADE_RETCODE_REJECT;return false;}
   if(mode==2){pending=r;out.retcode=TRADE_RETCODE_TIMEOUT;return false;}
   volume-=r.volume;out.volume=r.volume;out.retcode=TRADE_RETCODE_DONE;return true;
 }
};


using uint=unsigned int;
enum {PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M3=3,TIME_DATE=1,TIME_SECONDS=2};
template<class T> int ArraySize(const std::vector<T>&v){return (int)v.size();}
template<class T> void ArrayResize(std::vector<T>&v,int n){v.resize(n);}
string EnumToString(int x){return std::to_string(x);}
string TimeToString(datetime x,int){return std::to_string(x);}
template<class...T>void Print(T...){}

// Shared rejection policy. Data collection, detection and order submission stay with callers.
#ifndef MARCO_TRADE_REJECTION_MQH
#define MARCO_TRADE_REJECTION_MQH

enum ENUM_TRADE_REJECTION_ACTION { TRADE_ALLOW, TRADE_SKIP_NOW, TRADE_RETIRE_ZONE };
enum ENUM_TRADE_REJECTION_REASON
  {
   REJECT_NONE, REJECT_USED, REJECT_SESSION, REJECT_UNCONFIRMED,
   REJECT_PRECONF_TOUCH, REJECT_BOUNDARY, REJECT_MULTIPLE_PIVOTS, REJECT_EXPIRED,
   REJECT_OPPOSING_ORIGIN, REJECT_OPPOSING_CHOCH_LB, REJECT_OVERLAP,
   REJECT_SL, REJECT_NO_TP, REJECT_RR, REJECT_EXECUTION, REJECT_FORMATION
  };

struct STradeRejection
  {
   ENUM_TRADE_REJECTION_ACTION action;
   ENUM_TRADE_REJECTION_REASON reason;
   ENUM_TIMEFRAMES sourceTF;
   string opposingId;
   datetime eventTime;
  };

class CTradeRejection
  {
public:
   static STradeRejection Decision(ENUM_TRADE_REJECTION_ACTION action, ENUM_TRADE_REJECTION_REASON reason)
     {
      STradeRejection result;
      result.action = action; result.reason = reason;
      result.sourceTF = PERIOD_CURRENT; result.opposingId = ""; result.eventTime = 0;
      return result;
     }
   static bool Used(int touches, bool mitigated) { return touches > 0 || mitigated; }
   static void Consume(int &touches, int count = 1) { touches = MathMax(touches, count); }
   static void Mitigate(bool &mitigated, datetime &at, datetime now) { mitigated = true; at = now; }
   static void Retire(int &touches, bool &mitigated, datetime &at, datetime now)
     {
      if(Used(touches, mitigated)) return;
      touches++;
      Mitigate(mitigated, at, now);
     }
   static bool OutsideSession(datetime origin, datetime created, datetime confirmed, datetime start)
     { return origin < start || created < start || confirmed < start; }
   static bool Unconfirmed(datetime confirmedBar, int seconds, datetime now)
     { return now < confirmedBar + seconds; }
   static bool PreConfirmation(bool risky, int priceTouches, int pivotTouches, bool broken)
     { return broken || (!risky && (priceTouches > 0 || pivotTouches > 0)); }
   static bool BoundaryBroken(bool bull, double low, double high, double zLow, double zHigh, double buffer)
     { return bull ? low < zLow - buffer : high > zHigh + buffer; }
   static bool Intersects(double low, double high, double zLow, double zHigh)
     { return low <= zHigh && high >= zLow; }
   static bool NearEntry(bool bull, double low, double high, double zLow, double zHigh, double pip, int digits)
     { return bull ? low <= NormalizeDouble(zHigh + pip, digits) && high >= zLow :
                    high >= NormalizeDouble(zLow - pip, digits) && low <= zHigh; }
   static bool DirectEntry(bool bull, double bid, double ask, double zLow, double zHigh, double buffer)
     { return bull ? ask <= zHigh && bid >= zLow - buffer : bid >= zLow && ask <= zHigh + buffer; }
   static bool MultiplePivots(int count) { return count > 1; }
   static bool NeedsPivot(int count) { return count != 1; }
   static bool Expired(datetime now, datetime confirmation, int seconds)
     { return now > confirmation + seconds; }
   static bool M1Expired(datetime lastClosedBar, datetime confirmation, ENUM_TIMEFRAMES tf=PERIOD_M1)
     { return lastClosedBar > confirmation - PeriodSeconds(tf); }
   static bool M1Pivot(bool bull, bool high, datetime pivot, double price, datetime touch,
                       datetime available, datetime now, double zLow, double zHigh, ENUM_TIMEFRAMES tf=PERIOD_M1)
     { return high != bull && pivot >= touch - touch % PeriodSeconds(tf) && price >= zLow && price <= zHigh && available > touch && available <= now; }
   static bool OriginInside(datetime origin, double price, datetime created, datetime mitigation,
                            int seconds, double zLow, double zHigh, double buffer)
     {
      bool validTime = origin >= created && (mitigation == 0 || origin <= mitigation + seconds);
      return (validTime || origin == created) && price >= zLow - buffer && price <= zHigh + buffer;
     }
   // Direction is an unconditional symbol-level veto, independent of overlap/TP progress.
   // Callers restrict this to positions that are still open on the candidate symbol.
   static bool OppositeDirection(bool candidateBull, int openDirection)
     { return openDirection == (candidateBull ? -1 : 1); }
   // Price loss of the remaining position, not net realised P/L or commissions.
   static bool LosingPosition(int direction,double entry,double bid,double ask)
     {
      return MathIsValidNumber(entry) && MathIsValidNumber(bid) && MathIsValidNumber(ask) &&
             entry>0 && bid>0 && ask>=bid && (direction==1 || direction==-1) &&
             direction*((direction==1 ? bid : ask)-entry)<0;
     }
   static bool Overlap(bool allowed, double tpDistance, double covered)
     { return !allowed || tpDistance <= 0.0 || covered < 0.5 * tpDistance; }
   static bool InvalidSL(bool bull, double entry, double sl)
     { return bull ? sl >= entry : sl <= entry; }
   static bool StopTooClose(double risk, double minimum) { return risk <= minimum || risk <= 0.0; }
   static bool NoTP(double tp) { return tp == 0.0; }
   static bool LowRR(bool enabled, bool structural, double rr, double minimum)
     { return enabled && structural && rr < minimum; }
   static bool SizingInputs(double free, double risk, double step, double minimum, double maximum)
     { return free > 0 && risk > 0 && step > 0 && minimum > 0 && maximum >= minimum; }
   static bool MarginFits(double needed, double free) { return needed <= free * 0.90; }
   static bool CheckPassed(bool checked, uint code)
     { return checked && (code == 0 || code == TRADE_RETCODE_DONE); }
   static bool ReserveFits(double remaining, double free) { return remaining + 1e-8 >= free * 0.10; }
   static bool ExecutionAllowed(bool terminal, bool program, bool account, bool expert, datetime now, datetime next)
     { return terminal && program && account && expert && now >= next; }
   static bool ConsumeOrderResult(uint code)
     { return code == TRADE_RETCODE_PLACED || code == TRADE_RETCODE_DONE || code == TRADE_RETCODE_DONE_PARTIAL || code == TRADE_RETCODE_TIMEOUT; }
   static bool WrongOrigin(bool strict, bool bull, bool pivotHigh) { return strict && bull == pivotHigh; }
   static bool ActiveInducementOverlap(bool bull, double low, double high, datetime origin,
                                       bool indBull, double indLow, double indHigh, datetime formed, datetime mitigated)
     { return bull == indBull && formed <= origin && (mitigated == 0 || mitigated >= origin) && Intersects(low, high, indLow, indHigh); }
   static bool Clustered(double low, double high, double otherLow, double otherHigh, double tolerance)
     { return Intersects(low, high, otherLow - tolerance, otherHigh + tolerance); }
   static bool SameLB(bool bull, datetime origin, double low, double high, bool otherBull,
                      datetime otherOrigin, double otherLow, double otherHigh, double tolerance)
     { return bull == otherBull && (origin == otherOrigin || (MathAbs(low-otherLow) <= tolerance && MathAbs(high-otherHigh) <= tolerance)); }
   static int RequiredStructures(int minutes) { return minutes <= 5 ? 5 : 3; }
  };

// Immutable versions preserve the information available during chronological catch-up.
struct SRejectionEvent
  {
   string name;
   datetime time, available, originTime, until;
   double originPrice, linePrice;
  };
struct SRejectionLB
  {
   string id;
   bool bull, seen, entryVetoed;
   double low, high;
   datetime created, mitigation, choch, available, until;
  };

struct SRejectionIndMitigation
  {
   bool bull;
   datetime time, available;
  };

struct SRejectionIndZone
  {
   string id;
   bool bull;
   double low,high;
   datetime available,until,mitigated;
  };

class CTradeRejectionHistory
  {
private:
   std::vector<SRejectionEvent> events;
   std::vector<SRejectionLB> zones;
   std::vector<SRejectionIndMitigation> mitigations;
   std::vector<SRejectionIndZone> indZones;
   STradeRejection AllowWithTrace(string reason, bool diagnostics)
     {
      if(diagnostics) Print("[CHOCH AUDIT] decision=ALLOW reason=", reason);
      return CTradeRejection::Decision(TRADE_ALLOW, REJECT_NONE);
     }
public:
   void Reset() { ArrayResize(events, 0); ArrayResize(zones, 0); ArrayResize(mitigations,0); ArrayResize(indZones,0); }
   void ObserveIndZone(string id,bool bull,double low,double high,datetime available,bool mitigated)
     {
      if(id=="" || available<=0 || low>high) return;
      int n=ArraySize(indZones);
      for(int i=n-1;i>=0;i--)
         if(indZones[i].id==id)
           {
            if(mitigated)
              {
               for(int j=i;j>=0;j--) if(indZones[j].id==id && indZones[j].mitigated==0) indZones[j].mitigated=available;
               return;
              }
            if(indZones[i].mitigated>0 || (indZones[i].low==low && indZones[i].high==high)) return;
            indZones[i].until=available; break;
           }
      // A zone first discovered after mitigation cannot become a pending premise.
      if(mitigated) return;
      ArrayResize(indZones,n+1);
      indZones[n].id=id; indZones[n].bull=bull; indZones[n].low=low; indZones[n].high=high;
      indZones[n].available=available; indZones[n].until=0; indZones[n].mitigated=0;
     }
   void NearbyIndStatus(bool bull,double boundary,double distance,datetime touch,datetime now,
                        int &matches,int &pending,datetime &lastMitigation)
     {
      for(int i=0;i<ArraySize(indZones);i++)
        {
         SRejectionIndZone z=indZones[i];
         if(z.bull!=bull || z.available>touch || (z.until>0 && z.until<=touch) ||
            (z.mitigated>0 && z.mitigated<=touch)) continue;
         double gap=bull ? boundary-z.high : z.low-boundary;
         if(gap<0 || gap>distance) continue;
         matches++;
         if(z.mitigated<=0 || z.mitigated>now) pending++;
         else lastMitigation=MathMax(lastMitigation,z.mitigated);
        }
     }
   // Called only for INDs recognised before the mitigating candle opened.
   // Retain the first observation, even after the IND leaves the active registry.
   void ObserveIndMitigation(bool bull,datetime time,datetime available)
     {
      if(time<=0 || available<=time) return;
      for(int i=ArraySize(mitigations)-1;i>=0;i--)
         if(mitigations[i].bull==bull && mitigations[i].time==time) return;
      int n=ArraySize(mitigations); ArrayResize(mitigations,n+1);
      mitigations[n].bull=bull; mitigations[n].time=time; mitigations[n].available=available;
     }
   bool MitigatedOppositeInd(const SRejectionEvent &event,bool bull)
     {
      if(event.originTime<=0 || event.available<=event.originTime) return false;
      for(int i=ArraySize(mitigations)-1;i>=0;i--)
         if(mitigations[i].bull!=bull && mitigations[i].time>=event.originTime &&
            mitigations[i].time<event.available && mitigations[i].available<=event.available) return true;
      return false;
     }
   void Observe(string name, datetime time, datetime available, datetime originTime, double originPrice, double linePrice = 0.0)
     {
      if(time == 0 || name == "") return;
      int n = ArraySize(events);
      // A previous event may be reclassified after a newer event is recorded.
      // Keep its source and an availability-bounded version; do not reorder the market.
      for(int i=n-1;i>=0;i--)
         if(events[i].time==time)
           {
            if(events[i].name==name) return;
            originTime=events[i].originTime;
            originPrice=events[i].originPrice;
            events[i].until=available;
            break;
           }
      ArrayResize(events, n+1);
      events[n].name=name; events[n].time=time; events[n].available=available;
      events[n].originTime=originTime; events[n].originPrice=originPrice;
      events[n].linePrice=linePrice; events[n].until=0;
     }
   int EventCount() { return ArraySize(events); }
   bool EventAt(int index, datetime now, SRejectionEvent &event)
     {
      if(index<0 || index>=ArraySize(events) || events[index].available>now ||
         (events[index].until>0 && now>=events[index].until)) return false;
      event=events[index]; return true;
     }
   bool Latest(datetime now, SRejectionEvent &event)
     {
      bool found=false;
      for(int i=ArraySize(events)-1;i>=0;i--)
        {
         SRejectionEvent candidate;
         if(!EventAt(i,now,candidate)) continue;
         if(!found || candidate.time>event.time) { event=candidate; found=true; }
        }
      return found;
     }
   int ZoneCount() { return ArraySize(zones); }
   // Qualification for a fresh IND LB in a rejection-only cluster. The causal
   // event and its immediate successor must both belong to the new origin's
   // direction. Availability is preserved; future structures cannot qualify it.
   datetime FreshClusterQualification(bool bull,datetime origin,datetime cause,datetime now)
     {
      if(origin<=0 || cause<origin) return 0;
      int direction=bull ? 1 : -1;
      SRejectionEvent first,next; bool haveFirst=false,haveNext=false;
      for(int i=0;i<ArraySize(events);i++)
        {
         SRejectionEvent event;
         if(!EventAt(i,now,event)) continue;
         if(event.time==cause) { first=event; haveFirst=true; }
         if(event.time<=cause || StructureDirection(event.name)==0) continue;
         if(!haveNext || event.time<next.time) { next=event; haveNext=true; }
        }
      if(!haveFirst || !haveNext || StructureDirection(first.name)!=direction ||
         StructureDirection(next.name)!=direction) return 0;
      return MathMax(first.available,next.available);
     }
   bool ZoneAt(int index, SRejectionLB &zone)
     {
      if(index<0 || index>=ArraySize(zones)) return false;
      zone=zones[index]; return true;
     }
   void BeginZones()
     {
      for(int i=0; i<ArraySize(zones); i++) zones[i].seen=false;
     }
   void Zone(string id, bool bull, double low, double high, datetime created,
             datetime mitigation, datetime choch, datetime now, bool entryVetoed = false)
     {
      for(int i=ArraySize(zones)-1; i>=0; i--)
        {
         if(zones[i].id != id || zones[i].until != 0) continue;
         zones[i].seen=true;
         if(zones[i].bull==bull && zones[i].low==low && zones[i].high==high &&
            zones[i].created==created && zones[i].mitigation==mitigation && zones[i].choch==choch && zones[i].entryVetoed==entryVetoed) return;
         zones[i].until=now;
         break;
        }
      int n=ArraySize(zones); ArrayResize(zones,n+1);
      zones[n].entryVetoed=entryVetoed;
      zones[n].id=id; zones[n].bull=bull; zones[n].low=low; zones[n].high=high;
      zones[n].created=created; zones[n].mitigation=mitigation; zones[n].choch=choch;
      zones[n].available=now; zones[n].until=0; zones[n].seen=true;
     }
   void EndZones(datetime now)
     {
      for(int i=0; i<ArraySize(zones); i++)
         if(zones[i].until==0 && !zones[i].seen) zones[i].until=now;
     }
   static int StructureDirection(string name)
     {
      if(name=="BL-CHoCH" || name=="BL-BOS" || name=="BSL-Swept") return 1;
      if(name=="BR-CHoCH" || name=="BR-BOS" || name=="SSL-Swept") return -1;
      return 0;
     }
   bool ActiveSource(const SRejectionLB &lb,bool candidateBull,datetime now,ENUM_TIMEFRAMES tf)
     {
      return lb.bull!=candidateBull && lb.available<=now && (lb.until==0 || now<lb.until) &&
             (lb.mitigation==0 || now<lb.mitigation+PeriodSeconds(tf));
     }
   // Consult the same available/qualified LB snapshots as structural prevention.
   bool IncomingLeg(bool candidateBull,datetime origin,double price,datetime now,
                    ENUM_TIMEFRAMES tf,double buffer,string &id)
     {
      id="";
      if(origin<=0 || origin>now) return false;
      for(int b=ArraySize(zones)-1;b>=0;b--)
        {
         SRejectionLB lb=zones[b];
         if(!ActiveSource(lb,candidateBull,now,tf)) continue;
         if(CTradeRejection::OriginInside(origin,price,lb.created,lb.mitigation,PeriodSeconds(tf),lb.low,lb.high,buffer))
           { id=lb.id; return true; }
        }
      return false;
     }
   // Name retained for existing callers. The veto follows an uninterrupted
   // opposing CHoCH/BOS/sweep sequence, not just an immediately latest CHoCH.
   STradeRejection OpposingChoch(bool candidateBull, datetime legOrigin, datetime legEnd,
                                datetime touch, datetime now, ENUM_TIMEFRAMES tf, double buffer, bool diagnostics = false)
     {
      STradeRejection result=CTradeRejection::Decision(TRADE_ALLOW, REJECT_NONE);
      if(diagnostics)
         PrintFormat("[CHOCH AUDIT] source=%s target=%s at=%s touch=%s leg_origin=%s leg_end=%s",
                     EnumToString(tf), candidateBull ? "BL-LB" : "BR-LB", TimeToString(now, TIME_DATE|TIME_SECONDS),
                     TimeToString(touch, TIME_DATE|TIME_SECONDS), TimeToString(legOrigin, TIME_DATE|TIME_SECONDS),
                     TimeToString(legEnd, TIME_DATE|TIME_SECONDS));
      if(touch==0) return AllowWithTrace("NO_RECORDED_TOUCH", diagnostics);
      if(now<touch) return AllowWithTrace("TOUCH_NOT_YET_AVAILABLE", diagnostics);
      if(legOrigin==0) return AllowWithTrace("NO_MATCHING_INCOMING_LEG", diagnostics);
      if(legOrigin>touch) return AllowWithTrace("LEG_STARTED_AFTER_RECORDED_TOUCH", diagnostics);
      SRejectionEvent latest;
      if(!Latest(now,latest)) return AllowWithTrace("NO_AVAILABLE_STRUCTURE", diagnostics);
      int opposing=candidateBull ? -1 : 1;
      if(diagnostics)
         PrintFormat("[CHOCH AUDIT] latest=%s event=%s available=%s source_pivot=%s source_price=%.8f",
                     latest.name, TimeToString(latest.time, TIME_DATE|TIME_SECONDS), TimeToString(latest.available, TIME_DATE|TIME_SECONDS),
                     TimeToString(latest.originTime, TIME_DATE|TIME_SECONDS), latest.originPrice);
      if(StructureDirection(latest.name)!=opposing)
         return AllowWithTrace("LATEST_STRUCTURE_IS_NOT_OPPOSING", diagnostics);
      if(legEnd>0 && latest.time>legEnd)
         return AllowWithTrace("STRUCTURE_AFTER_TOUCHING_LEG_ENDED", diagnostics);
      SRejectionEvent ev=latest;
      for(int chain=0;chain<ArraySize(events);chain++)
        {
         // A candidate-direction event or reclassification ends the chain.
         if(StructureDirection(ev.name)!=opposing) break;
         if(ev.originTime>0 && ev.originTime<=legOrigin)
            for(int b=ArraySize(zones)-1;b>=0;b--)
              {
               SRejectionLB lb=zones[b];
               if(!ActiveSource(lb,candidateBull,now,tf)) continue;
               bool produced=lb.choch==ev.time;
               bool stemmed=false;
               if(!produced)
                  for(int v=b;v>=0;v--)
                    {
                     SRejectionLB source=zones[v];
                     if(source.id!=lb.id || source.available>ev.available ||
                        (source.until>0 && ev.available>=source.until)) continue;
                     stemmed=CTradeRejection::OriginInside(ev.originTime,ev.originPrice,source.created,
                               source.mitigation,PeriodSeconds(tf),source.low,source.high,buffer);
                     break;
                    }
               if(!produced && !stemmed) continue;
               result.action=TRADE_RETIRE_ZONE; result.reason=REJECT_OPPOSING_CHOCH_LB;
               result.sourceTF=tf; result.opposingId=lb.id; result.eventTime=ev.time;
               if(diagnostics)
                  PrintFormat("[CHOCH AUDIT] decision=REJECT reason=OPPOSING_STRUCTURE_LB source=%s LB=%s latest=%s linked=%s linked_at=%s origin=%s price=%.8f",
                              EnumToString(tf),lb.id,latest.name,ev.name,TimeToString(ev.time,TIME_DATE|TIME_SECONDS),
                              TimeToString(ev.originTime,TIME_DATE|TIME_SECONDS),ev.originPrice);
               return result;
              }
         // Event revisions are appended out of order. Select the preceding event
         // by its structural time, using only the version available at entry.
         SRejectionEvent previous; bool found=false;
         for(int e=ArraySize(events)-1;e>=0;e--)
           {
            SRejectionEvent candidate;
            if(!EventAt(e,now,candidate) || candidate.time>=ev.time) continue;
            if(!found || candidate.time>previous.time) { previous=candidate; found=true; }
           }
         if(!found) break;
         ev=previous;
        }
      return AllowWithTrace("NO_ACTIVE_OPPOSING_LB_LINKED_TO_STRUCTURE_CHAIN", diagnostics);
     }

  };
#endif

// Shared partial-exit policy with durable target extensions. Kind: 0=LB, 1=IND, 2=RR, 3=RR+1.
#ifndef MARCO_STAGED_TP_MQH
#define MARCO_STAGED_TP_MQH
#define MARCO_TP_CAPACITY 256
#define MARCO_OPPOSING_TF_SLOTS 21 // Setup, M1, and 19 native intermediate TFs.
struct SMarcoOpposingSequence
  {
   datetime seen[MARCO_OPPOSING_TF_SLOTS];
   int step, tf;
   datetime firstEvent;
   bool firstProfit, pending;
   double share, requestedLots;
   double closed[2], price[2];
   datetime time[2];
  };
struct SMarcoProfitGiveback
  {
   bool profitBooked, armed, done, pending;
   double peakR, lastQuote, closed, price;
   datetime quoteTime, confirmed, time;
  };
struct SMarcoTPPlan
  {
   int count, direction;
   double entry, initialSL, remaining, realizedR;
   bool breakeven;
   int kind[MARCO_TP_CAPACITY];
   double price[MARCO_TP_CAPACITY], fraction[MARCO_TP_CAPACITY], closed[MARCO_TP_CAPACITY], exitPrice[MARCO_TP_CAPACITY];
   datetime exitTime[MARCO_TP_CAPACITY], vicinityTime[MARCO_TP_CAPACITY];
   // Index 0 = one-time half exit; index 1 = emergency full exit.
   double structureClosed[2], structurePrice[2];
   datetime structureTime[2];
   double protectedSL; // Profit-side stop requested by a same-direction LB.
   int extensionCount;
   datetime extensionTime;
   SMarcoOpposingSequence sequence;
   datetime reversalEntryEvent; // Exact first CHoCH used after an opposing-LB wait.
   int reversalEntryTF;        // M1 normally; setup TF for the strong-momentum sequence.
   bool reversalEntryDone;      // Its immediate continuation has been resolved.
   SMarcoProfitGiveback giveback;
  };

// Kept outside the fixed-size plan so indicator cache records remain serializable.
struct SMarcoExtensionState
  {
   string seen; // Delimited timeframe + LB ID keys, retained for the life of the trade.
  };

class CMarcoStagedTP
  {
public:
   static string Name(int kind)
     {
      if(kind>=4) return IntegerToString(kind-3)+"R";
      return kind == 0 ? "LB" : (kind == 1 ? "IND" : (kind == 2 ? "RR" : "RR+1"));
     }

   static bool ValidTarget(int direction, double entry, double price)
     { return MathIsValidNumber(price) && price > 0.0 && direction * (price-entry) > 0.0; }

   // Zone selection must use the same executable target geometry as Build.
   // A raw zone at 1R can be below 1R after spread adjustment / tick rounding.
   static double AdjustTarget(bool buy,double price,double spreadAdjustment,double tickSize,int digits)
     {
      double adjusted=price-(buy ? 1 : -1)*spreadAdjustment;
      double units=adjusted/tickSize;
      return NormalizeDouble((buy ? MathFloor(units+1e-8) : MathCeil(units-1e-8))*tickSize,digits);
     }

   static bool ZoneTargetAtLeastOneR(bool buy,double entry,double risk,double price,
                                    double spreadAdjustment,double tickSize,int digits)
     {
      if(!MathIsValidNumber(entry) || !MathIsValidNumber(risk) || risk<=0 ||
         !MathIsValidNumber(tickSize) || tickSize<=0 || !MathIsValidNumber(spreadAdjustment) ||
         spreadAdjustment<0 || !ValidTarget(buy ? 1 : -1,entry,price)) return false;
      double target=AdjustTarget(buy,price,spreadAdjustment,tickSize,digits);
      return ValidTarget(buy ? 1 : -1,entry,target) &&
             (buy ? target-entry : entry-target)+MathMax(1.0,risk)*1e-10>=risk;
     }

   static bool ZoneTargetsBelowOneR(const SMarcoTPPlan &plan)
     {
      double risk=MathAbs(plan.entry-plan.initialSL);
      for(int i=0;i<plan.count;i++)
         if(plan.kind[i]<2 && plan.direction*(plan.price[i]-plan.entry)+MathMax(1.0,risk)*1e-10<risk)
            return true;
      return false;
     }

   static void Add(SMarcoTPPlan &plan, int kind, double price, double fraction)
     {
      int i = plan.count++;
      plan.kind[i] = kind;
      plan.price[i] = price;
      plan.fraction[i] = fraction;
     }

   static bool Build(SMarcoTPPlan &plan, bool buy, double entry, double sl,
                     double lb, double ind, double rr, int priority,
                     double spreadAdjustment, double tickSize, int digits)
     {
      ZeroMemory(plan);
      plan.direction = buy ? 1 : -1;
      plan.entry = entry;
      plan.initialSL = sl;
      plan.remaining = 1.0;
      double risk = plan.direction * (entry-sl);
      if(!MathIsValidNumber(risk) || risk <= 0 || !MathIsValidNumber(rr) || rr <= 0 ||
         !MathIsValidNumber(tickSize) || tickSize <= 0 || spreadAdjustment < 0 ||
         !MathIsValidNumber(spreadAdjustment) || priority < 0 || priority > 2) return false;
      bool hasLB = ValidTarget(plan.direction, entry, lb);
      bool hasIND = ValidTarget(plan.direction, entry, ind);
      int structural = (hasLB ? 1 : 0) + (hasIND ? 1 : 0);
      double fallback = entry + plan.direction * rr * risk;
      if(structural == 2)
        {
         Add(plan, 0, lb, priority == 0 ? 0.50 : 0.25);
         Add(plan, 1, ind, priority == 1 ? 0.50 : 0.25);
         Add(plan, 2, fallback, priority == 2 ? 0.50 : 0.25);
        }
      else if(structural == 1)
        {
         Add(plan, hasLB ? 0 : 1, hasLB ? lb : ind, priority == 2 ? 0.25 : 0.75);
         Add(plan, 2, fallback, priority == 2 ? 0.75 : 0.25);
        }
      else
        {
         if(rr!=1.0)
           {
            // Fixed-size arrays preserve binary indicator-cache serialization.
            if(rr>MARCO_TP_CAPACITY) return false;
            int stages=(int)MathCeil(rr);
            double share=1.0/stages;
            for(int i=0;i<stages;i++)
              {
               bool last=(i==stages-1);
               double multiple=last ? rr : i+1.0;
               Add(plan,last ? 2 : i+4,entry+plan.direction*multiple*risk,
                   last ? 1.0-share*(stages-1) : share);
              }
           }
         else
           {
         Add(plan, 2, fallback, 0.75);
         Add(plan, 3, entry + plan.direction * (rr+1.0) * risk, 0.25);
           }
        }
      for(int i=0; i<plan.count; i++)
        {
         // Round towards entry, preserving the existing spread-adjustment option.
         plan.price[i] = AdjustTarget(buy,plan.price[i],spreadAdjustment,tickSize,digits);
         // Do not silently turn an invalid adjusted TP into a different target.
         if(!ValidTarget(plan.direction, entry, plan.price[i])) return false;
        }
      return true;
     }

   static int Next(const SMarcoTPPlan &plan)
     {
      int next = -1;
      for(int i=0; i<plan.count; i++)
         if(plan.closed[i]+1e-9 < plan.fraction[i] &&
            (next < 0 || plan.direction*(plan.price[i]-plan.price[next]) < 0)) next=i;
      return next;
     }

   static double Farthest(const SMarcoTPPlan &plan)
     {
      double price = plan.price[0];
      for(int i=1; i<plan.count; i++)
         if(plan.direction*(plan.price[i]-price)>0) price=plan.price[i];
      return price;
     }

   static int LastPending(const SMarcoTPPlan &plan)
     {
      int last=-1;
      for(int i=0;i<plan.count;i++)
         if(plan.closed[i]+1e-9<plan.fraction[i] &&
            (last<0 || plan.direction*(plan.price[i]-plan.price[last])>0)) last=i;
      return last;
     }

   static double Stop(const SMarcoTPPlan &plan)
     {
      double stop=plan.breakeven ? plan.entry : plan.initialSL;
      if(plan.protectedSL>0 && plan.direction*(plan.protectedSL-stop)>0) stop=plan.protectedSL;
      return stop;
     }

   static void TightenStop(SMarcoTPPlan &plan, double candidate)
     {
      // Never cross to the loss side of entry, or loosen an already tighter stop.
      if(candidate<=0 || plan.direction*(candidate-plan.entry)<0) candidate=plan.entry;
      plan.breakeven=true;
      if(plan.protectedSL<=0 || plan.direction*(candidate-plan.protectedSL)>0) plan.protectedSL=candidate;
     }

   static bool Extend(SMarcoTPPlan &plan, int count, double rr, double tick, int digits, datetime now)
     {
      int last=LastPending(plan);
      if(last<0 || count<=0 || plan.remaining<=1e-9 || rr<=0 || tick<=0) return false;
      double distance=count*rr*MathAbs(plan.entry-plan.initialSL);
      double raw=plan.price[last]+plan.direction*distance;
      if(!MathIsValidNumber(raw) || !MathIsValidNumber(distance) || distance<=0 || raw<=0) return false;
      double units=raw/tick;
      double target=NormalizeDouble((plan.direction==1 ? MathCeil(units-1e-8) : MathFloor(units+1e-8))*tick,digits);
      if(target<=0 || plan.direction*(target-plan.price[last])<=0) return false;
      plan.price[last]=target;
      plan.vicinityTime[last]=0; // A near-touch of the old TP cannot close the extended target.
      plan.extensionCount+=count; plan.extensionTime=now;
      return true;
     }

   static int Primary(const SMarcoTPPlan &plan)
     {
      // Equal ladder portions retain the final fallback TP for overlap progress.
      if(plan.count>1 && plan.kind[0]>=4) return plan.count-1;
      int p=0;
      for(int i=1; i<plan.count; i++) if(plan.fraction[i]>plan.fraction[p]) p=i;
      return p;
     }

   static void RebaseFill(SMarcoTPPlan &plan, double fill, double rr, double adjustment, double tickSize, int digits)
     {
      plan.entry=fill;
      double risk=MathAbs(fill-plan.initialSL);
      // Zones and allocations stay frozen; RR distances use the actual filled entry.
      for(int i=0;i<plan.count;i++)
         if(plan.kind[i]>=2)
           {
            double multiple=plan.kind[i]>=4 ? plan.kind[i]-3.0 : rr+(plan.kind[i]==3 ? 1.0 : 0.0);
            double units=(fill+plan.direction*(multiple*risk-adjustment))/tickSize;
            plan.price[i]=NormalizeDouble((plan.direction==1 ? MathFloor(units+1e-8) : MathCeil(units-1e-8))*tickSize,digits);
           }
     }

   // Fit entry-time ladder allocations to executable original-volume shares.
   // Rounding residue stays at the final TP; never submit a sub-minimum close.
   static void FitLadderVolumes(SMarcoTPPlan &plan,double lots,double step,double minimum)
     {
      if(plan.count<2 || plan.kind[0]<4 || lots<=0 || step<=0 || minimum<=0) return;
      double allocated=0;
      for(int i=0;i<plan.count-1;i++)
        {
         double part=NormalizeDouble(MathFloor(lots*plan.fraction[i]/step+1e-8)*step,8);
         if(part+1e-9<minimum || lots-allocated-part+1e-9<minimum) part=0;
         plan.fraction[i]=part/lots;
         allocated+=part;
        }
      plan.fraction[plan.count-1]=(lots-allocated)/lots;
     }

   static double Lots(double maximum, double step, double minimum)
     {
      if(step<=0 || minimum<=0 || maximum<=0) return 0;
      double lots=NormalizeDouble(MathFloor(maximum/(4.0*step)+1e-8)*4.0*step,8);
      return lots/4.0+1e-9 >= minimum ? lots : 0.0;
     }

   // A stage closes a share of ORIGINAL volume, never a share of the remainder.
   static double Exit(SMarcoTPPlan &plan, int stage, double fraction, double price, datetime time,
                      bool normalTarget=true)
     {
      fraction = MathMin(fraction, plan.remaining);
      if(stage>=0) fraction=MathMin(fraction, plan.fraction[stage]-plan.closed[stage]);
      if(fraction<=1e-9) return 0;
      double reward=fraction*plan.direction*(price-plan.entry)/MathAbs(plan.entry-plan.initialSL);
      // A losing/BE partial does not disable profit protection, even if the
      // trade's cumulative realized P/L is negative after a later winning fill.
      if(reward>0) { plan.giveback.profitBooked=true; plan.giveback.pending=false; }
      plan.realizedR+=reward;
      plan.remaining=MathMax(0.0,plan.remaining-fraction);
      if(stage>=0)
        {
         plan.exitPrice[stage]=(plan.exitPrice[stage]*plan.closed[stage]+price*fraction)/(plan.closed[stage]+fraction);
         plan.closed[stage]+=fraction;
         plan.exitTime[stage]=time;
         // Only the normal, entry-time TP allocation is subject to this gate.
         // Structure exits can redistribute fractions and LB extensions have
         // their own stop rules; preserve their existing later-TP behaviour.
         bool otherScenario=!normalTarget || plan.extensionCount>0 ||
                            plan.structureClosed[0]>0 || plan.structureClosed[1]>0 ||
                            plan.sequence.closed[0]>0 || plan.sequence.closed[1]>0 || plan.giveback.closed>0;
         // Until another scenario intervenes, fractions are the frozen entry
         // allocations: 50/25/25 or 75/25. The exception is two fully closed
         // quarter targets: together they protect the remaining half at BE.
         // A touch or an incomplete broker execution does not complete a stage.
         int completedQuarters=0;
         for(int i=0;i<plan.count;i++)
            if(MathAbs(plan.fraction[i]-0.25)<1e-9 &&
               plan.closed[i]+1e-9>=plan.fraction[i]) completedQuarters++;
         if(otherScenario || completedQuarters>=2 || (plan.fraction[stage]>=0.5 &&
                              plan.closed[stage]+1e-9>=plan.fraction[stage]))
            plan.breakeven=true;
        }
      return reward;
     }

   // A share of currently open volume; neither side may violate the broker lot grid.
   static double PartialLots(double remainingLots, double share, double step, double minimum)
     {
      if(step<=0 || minimum<=0 || share<=0 || share>=1 || remainingLots<=0) return 0;
      double lots=NormalizeDouble(MathFloor(remainingLots*share/step+1e-8)*step,8);
      return lots+1e-9>=minimum && remainingLots-lots+1e-9>=minimum ? lots : 0.0;
     }

   // Only used immediately after entry, before any exit/management mutation.
   static bool RefreshEntryZoneTargets(SMarcoTPPlan &plan,double lb,double ind,double rr,int priority,
                                       double adjustment,double tickSize,int digits)
     {
      if(plan.remaining!=1.0 || plan.realizedR!=0.0) return false;
      SMarcoTPPlan replacement;
      if(!Build(replacement,plan.direction==1,plan.entry,plan.initialSL,lb,ind,rr,priority,
                adjustment,tickSize,digits)) return false;
      replacement.reversalEntryEvent=plan.reversalEntryEvent;
      replacement.reversalEntryTF=plan.reversalEntryTF;
      replacement.reversalEntryDone=plan.reversalEntryDone;
      plan=replacement;
      return true;
     }

   static double HalfLots(double remainingLots, double step, double minimum)
     { return PartialLots(remainingLots,0.5,step,minimum); }

   static double FloatingR(const SMarcoTPPlan &plan, double quote)
     { return plan.direction*(quote-plan.entry)/MathAbs(plan.entry-plan.initialSL); }

   static bool GivebackEligible(const SMarcoTPPlan &plan)
     { return plan.remaining>1e-9 && !plan.giveback.profitBooked && !plan.giveback.done; }

   static void GivebackObserve(SMarcoTPPlan &plan, double quote, double fallbackRR)
     {
      if(!GivebackEligible(plan) || quote<=0 || fallbackRR<=0 ||
         !MathIsValidNumber(quote) || MathAbs(plan.entry-plan.initialSL)<=0) return;
      double r=FloatingR(plan,quote);
      plan.giveback.peakR=MathMax(plan.giveback.peakR,r);
      if(r>fallbackRR*0.5+1e-10) plan.giveback.armed=true;
     }

   static bool GivebackProfitable(const SMarcoTPPlan &plan, double quote)
     {
      return MathIsValidNumber(quote) && quote>0 && MathIsValidNumber(plan.entry) && plan.entry>0 &&
             (plan.direction==1 || plan.direction==-1) && plan.direction*(quote-plan.entry)>0;
     }

   static bool GivebackReady(SMarcoTPPlan &plan, double quote, datetime now)
     {
      if(!GivebackEligible(plan) || !plan.giveback.pending || now<plan.giveback.confirmed) return false;
      if(!GivebackProfitable(plan,quote))
        {
         // Retain eligibility/peak, but require a fresh profitable entry-TF confirmation.
         plan.giveback.pending=false;
         return false;
        }
      return true;
     }

   static void GivebackConfirm(SMarcoTPPlan &plan, double closingQuote, datetime closedAt)
     {
      if(!GivebackEligible(plan) || !plan.giveback.armed || plan.giveback.pending ||
         !GivebackProfitable(plan,closingQuote)) return;
      if(plan.giveback.peakR-FloatingR(plan,closingQuote)>=1.0-1e-10)
        { plan.giveback.pending=true; plan.giveback.confirmed=closedAt; }
     }

   // The first quote of a new entry candle confirms the PREVIOUS entry candle's last
   // executable quote. A new-candle peak must never leak into that decision.
   static void GivebackTick(SMarcoTPPlan &plan, datetime now, double quote, double fallbackRR, int candleSeconds=60)
     {
      if(!GivebackEligible(plan) || candleSeconds<=0 || now<=0 || now<plan.giveback.quoteTime) return;
      if(plan.giveback.quoteTime>0 && now/candleSeconds>plan.giveback.quoteTime/candleSeconds)
         GivebackConfirm(plan,plan.giveback.lastQuote,(plan.giveback.quoteTime/candleSeconds+1)*candleSeconds);
      GivebackObserve(plan,quote,fallbackRR);
      plan.giveback.lastQuote=quote; plan.giveback.quoteTime=now;
     }

   static void GivebackFill(SMarcoTPPlan &plan, double lots, double price, datetime time,
                            double originalLots, double step, double minimum)
     {
      if(lots<=0 || originalLots<=0) return;
      double fraction=MathMin(lots/originalLots,plan.remaining);
      if(fraction<=1e-9) return;
      // Reuse allocation redistribution without consuming CHoCH/sequence exits
      // or requesting a new breakeven stop.
      double oldClosed[2],oldPrice[2]; datetime oldTime[2];
      for(int i=0;i<2;i++) { oldClosed[i]=plan.structureClosed[i]; oldPrice[i]=plan.structurePrice[i]; oldTime[i]=plan.structureTime[i]; }
      StructureExit(plan,false,fraction,price,time,originalLots,step,minimum,false);
      for(int i=0;i<2;i++) { plan.structureClosed[i]=oldClosed[i]; plan.structurePrice[i]=oldPrice[i]; plan.structureTime[i]=oldTime[i]; }
      double prior=plan.giveback.closed;
      plan.giveback.price=(plan.giveback.price*prior+price*fraction)/(prior+fraction);
      plan.giveback.closed+=fraction; plan.giveback.time=time;
      plan.giveback.done=true; plan.giveback.pending=false;
     }

   static void StructureExit(SMarcoTPPlan &plan, bool full, double fraction, double price,
                             datetime time, double originalLots, double step, double minimum,
                             bool moveToBreakeven=true)
     {
      double before=plan.remaining;
      fraction=MathMin(fraction,before);
      if(fraction<=1e-9) return;
      int index=full ? 1 : 0;
      double prior=plan.structureClosed[index];
      plan.structurePrice[index]=(plan.structurePrice[index]*prior+price*fraction)/(prior+fraction);
      plan.structureClosed[index]+=fraction; plan.structureTime[index]=time;
      Exit(plan,-1,fraction,price,time);
      if(!full && moveToBreakeven) plan.breakeven=true;
      // Reduce outstanding allocations proportionally, respecting broker volume steps.
      // Any indivisible residue stays at the farthest still-outstanding target.
      int last=-1; double allocated=0;
      for(int i=0;i<plan.count;i++)
        {
         double pending=plan.fraction[i]-plan.closed[i];
         if(pending<=1e-9) continue;
         if(last<0 || plan.direction*(plan.price[i]-plan.price[last])>0) last=i;
         double lots=NormalizeDouble(MathFloor(pending*plan.remaining/before*originalLots/step+1e-8)*step,8);
         if(lots+1e-9<minimum) lots=0;
         plan.fraction[i]=plan.closed[i]+lots/originalLots;
         allocated+=lots/originalLots;
        }
      if(last>=0) plan.fraction[last]+=MathMax(0.0,plan.remaining-allocated);
     }

   static void SequenceFill(SMarcoTPPlan &plan, double lots, double price, datetime time,
                            double originalLots, double step, double minimum)
     {
      int index=plan.sequence.step-1;
      if(index<0 || index>1 || lots<=0 || originalLots<=0) return;
      double fraction=MathMin(lots/originalLots,plan.remaining);
      if(fraction<=1e-9) return;
      double prior=plan.sequence.closed[index];
      plan.sequence.price[index]=(plan.sequence.price[index]*prior+price*fraction)/(prior+fraction);
      plan.sequence.closed[index]+=fraction; plan.sequence.time[index]=time;
      // Reuse allocation accounting without labelling these fills as legacy CHoCH exits.
      double oldClosed[2],oldPrice[2]; datetime oldTime[2];
      for(int i=0;i<2;i++) { oldClosed[i]=plan.structureClosed[i]; oldPrice[i]=plan.structurePrice[i]; oldTime[i]=plan.structureTime[i]; }
      StructureExit(plan,plan.sequence.share>=1,fraction,price,time,originalLots,step,minimum,
                    plan.direction*(price-plan.entry)>0);
      for(int i=0;i<2;i++) { plan.structureClosed[i]=oldClosed[i]; plan.structurePrice[i]=oldPrice[i]; plan.structureTime[i]=oldTime[i]; }
      plan.sequence.requestedLots=MathMax(0.0,plan.sequence.requestedLots-lots);
      if(plan.remaining<=1e-9 || plan.sequence.requestedLots<step*0.1)
        { plan.sequence.pending=false; plan.sequence.requestedLots=0; }
     }

   // OHLC fallback: bullish candle O-L-H-C; bearish candle O-H-L-C.
   // This is a deterministic simulation assumption, not reconstructed tick history.
   static void Bar(SMarcoTPPlan &plan, datetime time, double open, double high, double low, double close,
                   bool vicinity, double distance, bool rejection, datetime rejectionStart,
                   double &lastExit)
     {
      double path[4]; path[0]=open; path[1]=close>=open ? low : high;
      path[2]=close>=open ? high : low; path[3]=close;
      double stop=Stop(plan);
      if(plan.direction*(open-stop)<=0)
        { Exit(plan,-1,plan.remaining,open,time); lastExit=open; return; }
      for(int leg=0; leg<4 && plan.remaining>1e-9; leg++)
        {
         double end=path[leg];
         stop=Stop(plan);
         if(plan.direction*(end-stop)<=0)
           { Exit(plan,-1,plan.remaining,stop,time); lastExit=stop; return; }
         int stage=Next(plan);
         while(stage>=0 && plan.direction*(end-plan.price[stage])>=0)
           {
            double fill=leg==0 ? open : plan.price[stage];
            Exit(plan,stage,plan.fraction[stage]-plan.closed[stage],fill,time);
            lastExit=fill;
            stage=Next(plan);
           }
         if(vicinity && stage>=0 && plan.vicinityTime[stage]==0 &&
            plan.direction*(end-plan.price[stage])>=-distance) plan.vicinityTime[stage]=time;
        }
      if(vicinity && rejection && plan.direction*(close-plan.entry)>0)
         for(int i=0; i<plan.count; i++)
            if(plan.vicinityTime[i]>0 &&
               plan.closed[i]+1e-9<plan.fraction[i])
              {
               Exit(plan,i,plan.fraction[i]-plan.closed[i],close,time,false);
               lastExit=close;
              }
     }
  };
#endif

#ifndef MARCO_OPPOSING_SEQUENCE_MQH
#define MARCO_OPPOSING_SEQUENCE_MQH



struct SMarcoSequenceSignal
  {
   int action, step, tf; // 0=no close, 1=partial, 2=full remaining close.
   datetime eventTime;
   string lbId;
   double share;
   bool profit;
  };

class CMarcoOpposingSequence
  {
public:
   static bool SeparateOrigin(const SRejectionEvent &first,const SRejectionEvent &next)
     {
      return first.available>0 && next.available>first.available && next.time>=first.available &&
             next.originTime>=first.available && next.originTime<=next.time;
     }

   static int Direction(string name)
     {
      if(name=="BL-BOS" || name=="BL-CHoCH" || name=="BSL-Swept") return 1;
      if(name=="BR-BOS" || name=="BR-CHoCH" || name=="SSL-Swept") return -1;
      return 0;
     }

   static bool Source(CTradeRejectionHistory &history, const SRejectionEvent &event,
                      int direction, ENUM_TIMEFRAMES tf, string &id)
     {
      for(int i=history.ZoneCount()-1;i>=0;i--)
        {
         SRejectionLB lb;
         if(!history.ZoneAt(i,lb) || lb.bull!=(direction==1) || lb.available>event.available ||
            (lb.until>0 && event.available>=lb.until)) continue;
         if(lb.choch!=event.time &&
            !CTradeRejection::OriginInside(event.originTime,event.originPrice,lb.created,
                                          lb.mitigation,PeriodSeconds(tf),lb.low,lb.high,0)) continue;
         id=lb.id; return true;
        }
      return false;
     }

   // The first linked event may already be known when the position opens.
   // Consult its entry-time version, never a link/label discovered afterwards.
   // No historical partial is invented: only its adjacent post-entry opposing
   // event can request a full close, and only at an executable losing price.
   static bool PreEntryContinuation(CTradeRejectionHistory &history, int slot,
                                     ENUM_TIMEFRAMES tf, int direction, double entry,
                                     double executionPrice, datetime opened, datetime now,
                                     SMarcoOpposingSequence &state, SMarcoSequenceSignal &result)
     {
      if(state.step!=0 || state.pending || now<=opened || direction*(executionPrice-entry)>=0) return false;
      SRejectionEvent first; bool found=false;
      for(int i=0;i<history.EventCount();i++)
        {
         SRejectionEvent event;
         if(!history.EventAt(i,opened,event) || Direction(event.name)==0) continue;
         if(!found || event.time>first.time) { first=event; found=true; }
        }
      string id;
      if(!found || first.time>=opened || Direction(first.name)!=-direction ||
         !Source(history,first,-direction,tf,id)) return false;
      // A later reclassification reversing the first event cancels its chain.
      bool stillOpposing=false;
      SRejectionEvent next; found=false;
      for(int i=0;i<history.EventCount();i++)
        {
         SRejectionEvent event;
         if(!history.EventAt(i,now,event)) continue;
         if(event.time==first.time) stillOpposing=Direction(event.name)==-direction;
         if(event.time<=first.time || Direction(event.name)==0) continue;
         // Overlapping like structures cannot complete the pair. An opposing
         // interruption still cancels it, even when its own pivot overlaps.
         if(Direction(event.name)==-direction && !SeparateOrigin(first,event)) continue;
         if(!found || event.time<next.time) { next=event; found=true; }
        }
      if(!stillOpposing || !found || next.available<=opened || next.time<=state.seen[slot] ||
         Direction(next.name)!=-direction) return false;
      state.seen[slot]=next.time;
      state.step=2; state.tf=(int)tf; state.firstEvent=first.time; state.firstProfit=false;
      state.pending=true; state.share=1.0; state.requestedLots=0;
      result.action=2; result.step=2; result.tf=(int)tf; result.eventTime=next.time;
      result.lbId=id; result.share=1.0; result.profit=false;
      PrintFormat("[PRE-ENTRY OPPOSING CONTINUATION] source=%s LB=%s first=%s opened=%s second=%s region=SL share=100%%",
                  EnumToString(tf),id,TimeToString(first.time,TIME_DATE|TIME_SECONDS),
                  TimeToString(opened,TIME_DATE|TIME_SECONDS),TimeToString(next.time,TIME_DATE|TIME_SECONDS));
      return true;
     }

   static SMarcoSequenceSignal Advance(CTradeRejectionHistory &history, SMarcoOpposingSequence &state,
                                       int slot, ENUM_TIMEFRAMES tf, int direction, double entry,
                                       double executionPrice, datetime opened, datetime now, bool checkPreEntry=true)
     {
      SMarcoSequenceSignal result; ZeroMemory(result);
      if(state.pending || state.step>=2 || (state.step==1 && state.tf!=(int)tf)) return result;
      if(checkPreEntry && PreEntryContinuation(history,slot,tf,direction,entry,executionPrice,opened,now,state,result)) return result;
      // Select by event time, not insertion order: label revisions are appended
      // to history but must never become another first/second structure.
      for(int pass=0;pass<history.EventCount();pass++)
        {
         SRejectionEvent next; bool found=false;
         for(int i=0;i<history.EventCount();i++)
           {
            SRejectionEvent event;
            if(!history.EventAt(i,now,event) || event.time<=state.seen[slot] ||
               event.time<opened || event.available<=opened || Direction(event.name)==0) continue;
            if(!found || event.time<next.time) { next=event; found=true; }
           }
         if(!found) break;
         state.seen[slot]=next.time;
         int opposing=-direction;
         if(state.step==1)
           {
            SRejectionEvent firstEvent; bool haveFirst=false;
            for(int i=0;i<history.EventCount();i++)
              {
               SRejectionEvent first;
               if(history.EventAt(i,now,first) && first.time==state.firstEvent)
                 {
                  if(Direction(first.name)!=opposing) { state.step=2; return result; }
                  firstEvent=first; haveFirst=true;
                 }
              }
            // The next structural event must be adjacent on the SAME timeframe.
            // A return to the trade's direction cancels the outstanding second exit.
            if(Direction(next.name)!=opposing) { state.step=2; return result; }
            if(!haveFirst || !SeparateOrigin(firstEvent,next)) continue;
            state.step=2;
            result.profit=direction*(executionPrice-entry)>0;
            result.share=result.profit ? (state.firstProfit ? 0.25 : 0.0) : 1.0;
           }
         else
           {
            if(Direction(next.name)!=opposing || !Source(history,next,opposing,tf,result.lbId)) continue;
            state.step=1; state.tf=(int)tf; state.firstEvent=next.time;
            state.firstProfit=direction*(executionPrice-entry)>0;
            result.profit=state.firstProfit;
            result.share=result.profit ? 0.25 : 0.50;
           }
         result.step=state.step; result.tf=(int)tf; result.eventTime=next.time;
         result.action=result.share>=1 ? 2 : (result.share>0 ? 1 : 0);
         state.pending=result.action>0; state.share=result.share; state.requestedLots=0;
         return result;
        }
      return result;
     }
  };
#endif

#ifndef MARCO_OPPOSING_ENTRY_WAIT_MQH
#define MARCO_OPPOSING_ENTRY_WAIT_MQH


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
         if(next.originTime<state.indGuardCursor.available || m1.MitigatedOppositeInd(next,bull))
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
         dirty=dirty || m1.MitigatedOppositeInd(last,bull);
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

#ifndef MARCO_STAGED_TP_LIVE_MQH
#define MARCO_STAGED_TP_LIVE_MQH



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
   static string Path(long long magic, ulong identifier)
     {
      return "marcotrades\\LiveEA\\TP_"+IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+"_"+
             IntegerToString(magic)+"_"+IntegerToString(identifier)+".bin";
     }
   static bool Save(long long magic, ulong identifier, const SMarcoLiveTPState &state)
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
         FileWriteLong(f,(long long)state.plan.exitTime[i]); FileWriteLong(f,(long long)state.plan.vicinityTime[i]);
        }
      FileWriteInteger(f,state.pendingStage); FileWriteDouble(f,state.pendingBefore);
      FileWriteDouble(f,state.pendingVolume); FileWriteLong(f,(long long)state.pendingOrder);
      FileWriteLong(f,(long long)state.retryAt);
      for(int i=0;i<2;i++)
        {
         FileWriteDouble(f,state.plan.structureClosed[i]); FileWriteDouble(f,state.plan.structurePrice[i]);
         FileWriteLong(f,(long long)state.plan.structureTime[i]);
        }
      FileWriteInteger(f,state.structureAction);
      FileWriteDouble(f,state.plan.protectedSL); FileWriteInteger(f,state.plan.extensionCount);
      FileWriteLong(f,(long long)state.plan.extensionTime);
      int keys=StringLen(state.extension.seen); FileWriteInteger(f,keys);
      if(keys>0) FileWriteString(f,state.extension.seen,keys);
      for(int i=0;i<2;i++) FileWriteLong(f,(long long)state.plan.sequence.seen[i]);
      FileWriteInteger(f,state.plan.sequence.step); FileWriteInteger(f,state.plan.sequence.tf);
      FileWriteLong(f,(long long)state.plan.sequence.firstEvent);
      FileWriteInteger(f,state.plan.sequence.firstProfit ? 1 : 0);
      FileWriteInteger(f,state.plan.sequence.pending ? 1 : 0);
      FileWriteDouble(f,state.plan.sequence.share); FileWriteDouble(f,state.plan.sequence.requestedLots);
      for(int i=0;i<2;i++)
        {
         FileWriteDouble(f,state.plan.sequence.closed[i]); FileWriteDouble(f,state.plan.sequence.price[i]);
         FileWriteLong(f,(long long)state.plan.sequence.time[i]);
        }
      FileWriteLong(f,(long long)state.plan.reversalEntryEvent);
      FileWriteInteger(f,state.plan.reversalEntryDone ? 1 : 0);
      FileWriteInteger(f,state.plan.reversalEntryTF>0 ? state.plan.reversalEntryTF : (int)PERIOD_M1);
      for(int i=2;i<MARCO_OPPOSING_TF_SLOTS;i++) FileWriteLong(f,(long long)state.plan.sequence.seen[i]);
      FileWriteInteger(f,state.plan.giveback.profitBooked ? 1 : 0);
      FileWriteInteger(f,state.plan.giveback.armed ? 1 : 0);
      FileWriteInteger(f,state.plan.giveback.done ? 1 : 0);
      FileWriteInteger(f,state.plan.giveback.pending ? 1 : 0);
      FileWriteDouble(f,state.plan.giveback.peakR); FileWriteDouble(f,state.plan.giveback.lastQuote);
      FileWriteDouble(f,state.plan.giveback.closed); FileWriteDouble(f,state.plan.giveback.price);
      FileWriteLong(f,(long long)state.plan.giveback.quoteTime); FileWriteLong(f,(long long)state.plan.giveback.confirmed);
      FileWriteLong(f,(long long)state.plan.giveback.time);
      FileFlush(f);
      bool complete=FileTell(f)==(ulong)(MARCO_TP_STATE_BYTES(state.plan.count)+keys*2);
      FileClose(f);
      return complete && FileMove(temp,0,path,FILE_REWRITE);
     }
   static bool Load(long long magic, ulong identifier, SMarcoLiveTPState &state)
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
            long long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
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

   static bool Manage(CTrade &trade, long long magic, ulong identifier, string symbol,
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
            long long status=HistoryOrderGetInteger(state.pendingOrder,ORDER_STATE);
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
                           symbol,identifier,state.plan.giveback.peakR,(long long)state.plan.giveback.confirmed,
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


enum {ENTRY_TF_M1=1, ENTRY_TF_LB=0}; struct EntryContext { CTradeRejectionHistory rawExitHistory; };
template<class T>T* GetPointer(T &v){return &v;}
struct ZigZag;
struct CMarcoMomentumContext {int tf=2; CTradeRejectionHistory history; ZigZag *zz=nullptr;};
struct CMarcoMomentumContexts {
 std::vector<CMarcoMomentumContext*> v;bool available=true;
 int Count(){return v.size();} CMarcoMomentumContext* At(int i){return v.at(i);}
 CMarcoMomentumContext* Find(int tf){for(auto c:v)if(c->tf==tf)return c;return nullptr;}
 bool Advance(datetime){return available;}
};

class LiveObserver { public: int m_entryTF=ENTRY_TF_M1,m_tradeTF=PERIOD_M3; int EntryFrame(){return m_entryTF==ENTRY_TF_LB ? m_tradeTF : m_entryTF;} EntryContext *m1LBContext=nullptr; CTradeRejectionHistory m_htfRawExit; CMarcoMomentumContexts m_momentumContexts;
   CTradeRejectionHistory *MomentumHistory(ENUM_TIMEFRAMES tf)
     {
      if(tf==EntryFrame()) return m1LBContext==NULL ? NULL : GetPointer(m1LBContext->rawExitHistory);
      if(tf==m_tradeTF) return GetPointer(m_htfRawExit);
      CMarcoMomentumContext *context=m_momentumContexts.Find(tf);
      return context==NULL ? NULL : GetPointer(context->history);
     }
   bool FailedMomentumEntry(SMarcoTPPlan &plan,datetime opened,datetime now,double price,SMarcoSequenceSignal &signal)
     {
      ENUM_TIMEFRAMES tf=(ENUM_TIMEFRAMES)(plan.reversalEntryTF>0 ? plan.reversalEntryTF : (int)EntryFrame());
      CTradeRejectionHistory *history=MomentumHistory(tf);
      if(history==NULL) return false;
      return CMarcoOpposingEntryWait::FailedEntry(*history,plan,opened,now,price,signal,tf);
     }
   CTradeRejectionHistory *OpposingExitHistory(int pass,bool preferM1,int &slot,ENUM_TIMEFRAMES &tf)
     {
      if(pass<2)
        {
         bool m1=(pass==0 ? preferM1 : !preferM1);
         slot=m1 ? 1 : 0; tf=m1 ? EntryFrame() : m_tradeTF;
         if(m1) return m1LBContext==NULL || m_tradeTF==EntryFrame() ? NULL : GetPointer(m1LBContext->rawExitHistory);
         return GetPointer(m_htfRawExit);
        }
      int index=m_momentumContexts.Count()-1-(pass-2);
      CMarcoMomentumContext *context=m_momentumContexts.At(index);
      if(context==NULL) return NULL;
      slot=2+index; tf=context->tf;
      return slot<MARCO_OPPOSING_TF_SLOTS ? GetPointer(context->history) : NULL;
     }
   SMarcoSequenceSignal ObserveOpposingSequence(SMarcoTPPlan &plan, datetime opened, datetime now, double price)
     {
      SMarcoSequenceSignal signal; ZeroMemory(signal);
      if(FailedMomentumEntry(plan,opened,now,price,signal))
        {
         PrintFormat("[ENTRY CHOCH FAILED] entry_event=%s reversal=%s region=SL close=100%%",
                     TimeToString(plan.reversalEntryEvent,TIME_DATE|TIME_SECONDS),TimeToString(signal.eventTime,TIME_DATE|TIME_SECONDS));
         return signal;
        }
      bool preferM1=m_entryTF != ENTRY_TF_LB;
      // Full pre-entry continuations on ANY monitored TF precede ordinary partials.
      int passes=2+m_momentumContexts.Count();
      if(plan.sequence.step==0 && !plan.sequence.pending)
         for(int pass=0;pass<passes;pass++)
           {
            int slot=0; ENUM_TIMEFRAMES tf=PERIOD_CURRENT;
            CTradeRejectionHistory *history=OpposingExitHistory(pass,preferM1,slot,tf);
            if(history==NULL) continue;
            if(CMarcoOpposingSequence::PreEntryContinuation(*history,slot,tf,
                  plan.direction,plan.entry,price,opened,now,plan.sequence,signal)) return signal;
           }
      for(int pass=0;pass<passes;pass++)
        {
         int slot=0; ENUM_TIMEFRAMES tf=PERIOD_CURRENT;
         CTradeRejectionHistory *history=OpposingExitHistory(pass,preferM1,slot,tf);
         if(history==NULL) continue;
         signal=CMarcoOpposingSequence::Advance(*history,plan.sequence,slot,tf,
                                               plan.direction,plan.entry,price,opened,now,false);
         if(signal.step>0 || plan.sequence.step>=2) break;
        }
      return signal;
     }
};
class BacktestObserver { public: int m_entryTF=ENTRY_TF_M1,m_tradeTF=PERIOD_M3; int EntryFrame(){return m_entryTF==ENTRY_TF_LB ? m_tradeTF : m_entryTF;} EntryContext *m1LBContext=nullptr; CTradeRejectionHistory m_htfRawExit; CMarcoMomentumContexts m_momentumContexts;
   CTradeRejectionHistory *MomentumHistory(ENUM_TIMEFRAMES tf)
     {
      if(tf==EntryFrame()) return m1LBContext==NULL ? NULL : GetPointer(m1LBContext->rawExitHistory);
      if(tf==m_tradeTF) return GetPointer(m_htfRawExit);
      CMarcoMomentumContext *context=m_momentumContexts.Find(tf);
      return context==NULL ? NULL : GetPointer(context->history);
     }
   bool FailedMomentumEntry(SMarcoTPPlan &plan,datetime opened,datetime now,double price,SMarcoSequenceSignal &signal)
     {
      ENUM_TIMEFRAMES tf=(ENUM_TIMEFRAMES)(plan.reversalEntryTF>0 ? plan.reversalEntryTF : (int)EntryFrame());
      CTradeRejectionHistory *history=MomentumHistory(tf);
      if(history==NULL) return false;
      return CMarcoOpposingEntryWait::FailedEntry(*history,plan,opened,now,price,signal,tf);
     }
   CTradeRejectionHistory *OpposingExitHistory(int pass,bool preferM1,int &slot,ENUM_TIMEFRAMES &tf)
     {
      if(pass<2)
        {
         bool m1=(pass==0 ? preferM1 : !preferM1);
         slot=m1 ? 1 : 0; tf=m1 ? EntryFrame() : m_tradeTF;
         if(m1) return m1LBContext==NULL || m_tradeTF==EntryFrame() ? NULL : GetPointer(m1LBContext->rawExitHistory);
         return GetPointer(m_htfRawExit);
        }
      int index=m_momentumContexts.Count()-1-(pass-2);
      CMarcoMomentumContext *context=m_momentumContexts.At(index);
      if(context==NULL) return NULL;
      slot=2+index; tf=context->tf;
      return slot<MARCO_OPPOSING_TF_SLOTS ? GetPointer(context->history) : NULL;
     }
   SMarcoSequenceSignal ObserveOpposingSequence(SMarcoTPPlan &plan, datetime opened, datetime now, double price)
     {
      SMarcoSequenceSignal signal; ZeroMemory(signal);
      if(FailedMomentumEntry(plan,opened,now,price,signal))
        {
         PrintFormat("[ENTRY CHOCH FAILED] entry_event=%s reversal=%s region=SL close=100%%",
                     TimeToString(plan.reversalEntryEvent,TIME_DATE|TIME_SECONDS),TimeToString(signal.eventTime,TIME_DATE|TIME_SECONDS));
         return signal;
        }
      bool preferM1=m_entryTF != ENTRY_TF_LB;
      // Full pre-entry continuations on ANY monitored TF precede ordinary partials.
      int passes=2+m_momentumContexts.Count();
      if(plan.sequence.step==0 && !plan.sequence.pending)
         for(int pass=0;pass<passes;pass++)
           {
            int slot=0; ENUM_TIMEFRAMES tf=PERIOD_CURRENT;
            CTradeRejectionHistory *history=OpposingExitHistory(pass,preferM1,slot,tf);
            if(history==NULL) continue;
            if(CMarcoOpposingSequence::PreEntryContinuation(*history,slot,tf,
                  plan.direction,plan.entry,price,opened,now,plan.sequence,signal)) return signal;
           }
      for(int pass=0;pass<passes;pass++)
        {
         int slot=0; ENUM_TIMEFRAMES tf=PERIOD_CURRENT;
         CTradeRejectionHistory *history=OpposingExitHistory(pass,preferM1,slot,tf);
         if(history==NULL) continue;
         signal=CMarcoOpposingSequence::Advance(*history,plan.sequence,slot,tf,
                                               plan.direction,plan.entry,price,opened,now,false);
         if(signal.step>0 || plan.sequence.step>=2) break;
        }
      return signal;
     }
};

int checks=0;
void check(bool v){++checks;if(!v){std::cerr<<"Failed check "<<checks<<"\n";abort();}}
void eqAt(double a,double b,int line){if(std::abs(a-b)>=1e-8)std::cerr<<"line="<<line<<" actual="<<a<<" expected="<<b<<"\n";check(std::abs(a-b)<1e-8);}
#define eq(a,b) eqAt(a,b,__LINE__)
SMarcoTPPlan plan(int d){SMarcoTPPlan p;check(CMarcoStagedTP::Build(p,d==1,100,100-d*10,100+d*20,100+d*30,1,2,0,.01,2));return p;}
void event(CTradeRejectionHistory &h,int d,int t,string name=""){
 if(name=="") name=d==1?"BR-CHoCH":"BL-CHoCH";
 h.Observe(name,t,t+60,t==200?150:t-20,105,105);
}
void source(CTradeRejectionHistory &h,int d,int available=260){
 h.BeginZones();h.Zone("raw-opposing",d==-1,104,106,150,0,200,available);h.EndZones(available);
}
SMarcoSequenceSignal advance(CTradeRejectionHistory &h,SMarcoTPPlan &p,double price,int now,int slot=0,int tf=3){
 return CMarcoOpposingSequence::Advance(h,p.sequence,slot,tf,p.direction,p.entry,price,100,now);
}
void fill(SMarcoTPPlan &p,double price,int now){
 double lots=p.sequence.share>=1?4*p.remaining:CMarcoStagedTP::PartialLots(4*p.remaining,p.sequence.share,.01,.01);
 p.sequence.requestedLots=lots;CMarcoStagedTP::SequenceFill(p,lots,price,now,4,.01,.01);
}
void reset(int d){files.clear();handles.clear();volume=4;sl=100-d*10;tp=100+d*30;bid=ask=100;step=.01;sends=mode=0;modifyAllowed=enabled=true;clockNow=1000;}
SMarcoLiveTPState load(){SMarcoLiveTPState s;check(CMarcoLiveStagedTP::Load(magic,identifier,s));return s;}
void save(SMarcoTPPlan p){SMarcoLiveTPState s{};s.plan=p;s.lots=4;s.riskCash=40;s.pendingStage=-1;check(CMarcoLiveStagedTP::Save(magic,identifier,s));}
void preentry(CTradeRejectionHistory &h,int d,string kind,bool sweep=false,int available=60){
 h.Observe(sweep?(d==1?"SSL-Swept":"BSL-Swept"):(d==1?"BR-CHoCH":"BL-CHoCH"),40,available,20,105,105);
 h.BeginZones();h.Zone(kind,d==-1,104,106,20,0,40,available);h.EndZones(available);
}
void continuation(CTradeRejectionHistory &h,int d,int time=120,int available=180){
 // This BOS no longer originates within the LB: it must inherit the first link.
 h.Observe(d==1?"BR-BOS":"BL-BOS",time,available,time-10,95,95);
}
void preentryTests(){
 for(int d:{-1,1})for(int tf:{1,3})for(bool swept:{false,true}){
  string kind=d==1?(swept?"BR-LB-SSL":"BR-LB-IND"):(swept?"BL-LB-BSL":"BL-LB-IND");
  int slot=tf==1?1:0;
  // IND and sweep sources both support CHoCH -> entry -> adjacent BOS.
  for(bool sweepLabel:{false,true}){
   auto p=plan(d);CTradeRejectionHistory h;preentry(h,d,kind,sweepLabel);
   eq(advance(h,p,100-d*2,100,slot,tf).action,0);eq(p.sequence.step,0);
   continuation(h,d);eq(advance(h,p,100-d*2,179,slot,tf).action,0);
   auto a=advance(h,p,100-d*2,180,slot,tf);
   eq(a.action,2);eq(a.step,2);eq(a.share,1);eq(a.tf,tf);check(a.lbId==kind);
   eq(p.sequence.firstEvent,40);eq(p.sequence.closed[0],0);check(!p.breakeven);
   fill(p,100-d*2,180);eq(p.remaining,0);eq(p.sequence.closed[1],1);
   eq(advance(h,p,100-d*2,190,slot,tf).action,0);
  }
  // An event's closed-bar availability, not its candle's open, is decisive.
  auto p=plan(d);CTradeRejectionHistory h;preentry(h,d,kind);continuation(h,d,80,140);
  eq(advance(h,p,100-d*2,140,slot,tf).action,2);
  // TP or exact entry price cannot trigger the new losing-price full exit.
  for(double price:{100.0,100.0+d*2}){
   p=plan(d);h.Reset();preentry(h,d,kind);continuation(h,d);
   eq(advance(h,p,price,180,slot,tf).action,0);
   eq(advance(h,p,100-d*2,190,slot,tf).action,0); // No delayed reuse of a consumed BOS.
  }
  // There is no close just because the pre-entry structure exists.
  p=plan(d);h.Reset();preentry(h,d,kind);
  eq(advance(h,p,100-d*2,500,slot,tf).action,0);
  // A newer structure already known at entry interrupts the seed.
  h.Observe(d==1?"BL-BOS":"BR-BOS",70,90,65,95,95);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // An intervening post-entry direction change also breaks adjacency.
  p=plan(d);h.Reset();preentry(h,d,kind);
  h.Observe(d==1?"BL-BOS":"BR-BOS",110,150,105,95,95);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // A revision of the first event to the opposite direction cancels the link.
  p=plan(d);h.Reset();preentry(h,d,kind);
  h.Observe(d==1?"BSL-Swept":"SSL-Swept",40,160,20,105,105);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // Neither a later LB nor a later relabel may retrofit a pre-entry first event.
  p=plan(d);h.Reset();preentry(h,d,kind);h.Reset();
  h.Observe(d==1?"BR-CHoCH":"BL-CHoCH",40,60,20,105,105);
  h.BeginZones();h.Zone(kind,d==-1,104,106,20,0,40,130);h.EndZones(130);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  p=plan(d);h.Reset();preentry(h,-d,kind);
  h.Observe(d==1?"BR-CHoCH":"BL-CHoCH",40,130,20,105,105);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // An unlinked latest opposing event cannot borrow an older LB's link.
  p=plan(d);h.Reset();preentry(h,d,kind);continuation(h,d,70,90);continuation(h,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // Histories from different TFs must never form a pair together.
  p=plan(d);h.Reset();preentry(h,d,kind);CTradeRejectionHistory other;continuation(other,d);
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  eq(advance(other,p,100-d*2,180,1-slot,tf==1?3:1).action,0);
  // Existing/recovered cursors must not replay an event already consumed.
  p=plan(d);h.Reset();preentry(h,d,kind);continuation(h,d);p.sequence.seen[slot]=120;
  eq(advance(h,p,100-d*2,180,slot,tf).action,0);
  // Durable live close of the actual remainder, retry after rejection/reload.
  reset(d);p=plan(d);p.remaining=.75;volume=3;h.Reset();preentry(h,d,kind);continuation(h,d);
  save(p);auto restored=load();advance(h,restored.plan,100-d*2,180,slot,tf);save(restored.plan);
  CTrade trade;bid=ask=100-d*2;mode=1;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
  eq(volume,3);eq(load().plan.sequence.requestedLots,3);check(load().plan.sequence.pending);
  mode=0;clockNow+=6;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
  eq(volume,0);eq(load().plan.sequence.closed[0],0);eq(load().plan.sequence.closed[1],.75);
  eq(load().plan.sequence.firstEvent,40);eq(sends,2);
 }
}
template<class Observer>void observerTests(){
 // Failed-entry tracking follows the selected intermediate TF, not setup/M1.
 for(int d:{-1,1}){
  Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;
  CMarcoMomentumContext middle;middle.tf=3;o.m_momentumContexts.v.push_back(&middle);
  middle.history.Observe(d==1?"BL-CHoCH":"BR-CHoCH",120,180,100,105,110);
  middle.history.Observe(d==1?"SSL-Swept":"BSL-Swept",120,360,100,105,110);
  middle.history.Observe(d==1?"BR-BOS":"BL-BOS",300,360,280,105,110);
  auto p=plan(d);p.reversalEntryEvent=120;p.reversalEntryTF=3;
  auto a=o.ObserveOpposingSequence(p,240,359,100-d*2);eq(a.action,0);
  a=o.ObserveOpposingSequence(p,240,360,100-d*2);eq(a.action,2);eq(a.tf,3);eq(a.share,1);
  check(p.reversalEntryDone);
  p=plan(d);p.reversalEntryEvent=120;p.reversalEntryTF=1;
  eq(o.ObserveOpposingSequence(p,240,360,100-d*2).action,0);
 }
 for(int d:{-1,1})for(bool onM1:{false,true})for(int mode:{ENTRY_TF_M1}){
  Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_entryTF=mode;
  auto &full=onM1?m1.rawExitHistory:o.m_htfRawExit;
  auto &partial=onM1?o.m_htfRawExit:m1.rawExitHistory;
  preentry(full,d,"pre-entry-LB");continuation(full,d,300,360);
  // The other TF has an ordinary first linked structure in the same cycle.
  event(partial,d,200);source(partial,d);
  auto p=plan(d);auto a=o.ObserveOpposingSequence(p,100,360,100-d*2);
  eq(a.action,2);eq(a.share,1);eq(a.tf,onM1?1:3);eq(p.sequence.closed[0],0);
  // Profit-side execution retains the normal partial policy on the other TF.
  p=plan(d);a=o.ObserveOpposingSequence(p,100,360,100+d*2);
  eq(a.action,1);eq(a.share,.25);eq(a.tf,onM1?3:1);
 }
 // LB-TF mode now has one endpoint. A separately seeded old M1 context cannot close it.
 for(int d:{-1,1}){
  Observer same;EntryContext extra;same.m_entryTF=ENTRY_TF_LB;same.m_tradeTF=3;same.m1LBContext=&extra;
  event(extra.rawExitHistory,d,200);source(extra.rawExitHistory,d);
  auto only=plan(d);eq(same.ObserveOpposingSequence(only,100,260,100+d*2).action,0);
  event(same.m_htfRawExit,d,300);source(same.m_htfRawExit,d);
  auto signal=same.ObserveOpposingSequence(only,100,360,100+d*2);eq(signal.action,1);eq(signal.tf,3);
 }
 // A setup on M1 is observed once, not paired with a duplicate M1 context.
 Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=PERIOD_M1;
 preentry(o.m_htfRawExit,1,"M1-LB");continuation(o.m_htfRawExit,1);
 auto p=plan(1);eq(o.ObserveOpposingSequence(p,100,180,98).action,2);
 eq(o.ObserveOpposingSequence(p,100,181,98).action,0);
}

template<class Observer>void multiTFTests(){
 for(int d:{-1,1})for(int mode:{ENTRY_TF_M1}){
  // Both endpoint priorities are retained; intermediate priorities descend.
  for(int candidate:{1,5,4,3,2}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c2,c3,c4;c2.tf=2;c3.tf=3;c4.tf=4;
   o.m_momentumContexts.v={&c2,&c3,&c4};
   event(c2.history,d,200);source(c2.history,d);
   if(candidate!=2){event(c3.history,d,200);source(c3.history,d);}
   if(candidate==4||candidate==5||candidate==1){event(c4.history,d,200);source(c4.history,d);}
   if(candidate==5||candidate==1){event(o.m_htfRawExit,d,200);source(o.m_htfRawExit,d);}
   if(candidate==1){event(m1.rawExitHistory,d,200);source(m1.rawExitHistory,d);}
   auto p=plan(d);eq(o.ObserveOpposingSequence(p,100,259,100+d*2).action,0);
   auto a=o.ObserveOpposingSequence(p,100,260,100+d*2);
   eq(a.action,1);eq(a.share,.25);eq(a.tf,candidate==1?(mode==ENTRY_TF_M1?1:5):candidate);
   eq(o.ObserveOpposingSequence(p,100,260,100+d*2).action,0); // Pending: no duplicate.
  }
  // Every intermediate can own the sequence, with no takeover by another TF.
  for(int selected:{2,3,4})for(bool firstProfit:{false,true})for(bool secondProfit:{false,true}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c2,c3,c4;c2.tf=2;c3.tf=3;c4.tf=4;o.m_momentumContexts.v={&c2,&c3,&c4};
   auto &h=o.m_momentumContexts.Find(selected)->history;event(h,d,200);source(h,d);
   auto p=plan(d);auto a=o.ObserveOpposingSequence(p,100,260,100+d*(firstProfit?2:-2));
   eq(a.tf,selected);eq(a.share,firstProfit?.25:.5);eq(p.sequence.seen[selected],200);
   fill(p,100+d*(firstProfit?2:-2),260);
   // Higher/lower/endpoint events cannot become a second exit or new first exit.
   for(auto c:o.m_momentumContexts.v)if(c->tf!=selected){event(c->history,d,300);source(c->history,d,360);}
   event(m1.rawExitHistory,d,300);source(m1.rawExitHistory,d,360);
   event(o.m_htfRawExit,d,300);source(o.m_htfRawExit,d,360);
   eq(o.ObserveOpposingSequence(p,100,360,100-d*2).action,0);eq(p.sequence.step,1);
   // Save/reload retains the selected TF, its cursor, and original first-profit flag.
   save(p);p=load().plan;eq(p.sequence.tf,selected);eq(p.sequence.seen[selected],200);
   continuation(h,d,400,460);
   a=o.ObserveOpposingSequence(p,100,460,100+d*(secondProfit?3:-3));
   eq(a.tf,selected);eq(a.share,secondProfit?(firstProfit?.25:0):1);eq(p.sequence.step,2);
   if(a.share>0)fill(p,100+d*(secondProfit?3:-3),460);
   eq(p.remaining,secondProfit?(firstProfit?.5625:.5):0);
   eq(o.ObserveOpposingSequence(p,100,500,100-d*2).action,0);
  }
  // Cancel on an adjacent pro-position event or a revision of the first event.
  for(bool revision:{false,true}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c;c.tf=4;o.m_momentumContexts.v={&c};
   event(c.history,d,200);source(c.history,d);auto p=plan(d);
   o.ObserveOpposingSequence(p,100,260,100+d*2);fill(p,100+d*2,260);
   if(revision){c.history.Observe(d==1?"BSL-Swept":"SSL-Swept",200,360,150,105,105);continuation(c.history,d,300,360);}
   else event(c.history,d,300,d==1?"BL-BOS":"BR-BOS");
   event(o.m_htfRawExit,d,300);source(o.m_htfRawExit,d,360);
   eq(o.ObserveOpposingSequence(p,100,360,100-d*2).action,0);eq(p.sequence.step,2);
   eq(o.ObserveOpposingSequence(p,100,500,100-d*2).action,0);
  }
  // An intermediate full pre-entry continuation takes precedence over endpoint partials.
  for(int selected:{2,3,4}){
   Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;o.m_entryTF=mode;
   CMarcoMomentumContext c;c.tf=selected;o.m_momentumContexts.v={&c};
   preentry(c.history,d,"intermediate-raw-LB");continuation(c.history,d,300,360);
   event(m1.rawExitHistory,d,200);source(m1.rawExitHistory,d);
   event(o.m_htfRawExit,d,200);source(o.m_htfRawExit,d);
   auto p=plan(d);auto a=o.ObserveOpposingSequence(p,100,360,100-d*2);
   eq(a.action,2);eq(a.tf,selected);eq(a.share,1);eq(p.sequence.closed[0],0);
  }
  // No cross-TF borrowing of an LB or pre-entry event.
  Observer o;EntryContext m1;o.m1LBContext=&m1;o.m_tradeTF=5;
  CMarcoMomentumContext c2,c3;c2.tf=2;c3.tf=3;o.m_momentumContexts.v={&c2,&c3};
  source(c2.history,d);event(c3.history,d,200);auto p=plan(d);
  eq(o.ObserveOpposingSequence(p,100,260,100-d*2).action,0);
 }
 // All 19 intermediate slots persist, including the largest supported index.
 reset(1);auto p=plan(1);
 for(int i=0;i<MARCO_OPPOSING_TF_SLOTS;i++)p.sequence.seen[i]=100+i;
 save(p);auto restored=load();
 for(int i=0;i<MARCO_OPPOSING_TF_SLOTS;i++)eq(restored.plan.sequence.seen[i],100+i);
 // Upgrade an active v7 pending sequence without losing its lock or replaying intermediates.
 p.sequence.step=1;p.sequence.tf=3;p.sequence.firstEvent=200;p.sequence.firstProfit=true;
 p.sequence.pending=true;p.sequence.share=.25;p.sequence.requestedLots=1;save(p);
 auto &old=files[CMarcoLiveStagedTP::Path(magic,identifier)];old.resize(452);
 int32_t v7=7;std::memcpy(old.data(),&v7,4);restored=load();
 eq(restored.plan.sequence.seen[0],100);eq(restored.plan.sequence.seen[1],101);
 eq(restored.plan.sequence.tf,3);eq(restored.plan.sequence.step,1);check(restored.plan.sequence.pending);
 eq(restored.plan.sequence.requestedLots,1);eq(restored.plan.sequence.firstEvent,200);
 for(int i=2;i<MARCO_OPPOSING_TF_SLOTS;i++)eq(restored.plan.sequence.seen[i],1000);
 clockNow=2000;restored=load();eq(restored.plan.sequence.seen[20],1000);
 // Truncated v8 cannot be accepted as a valid durable state.
 files[CMarcoLiveStagedTP::Path(magic,identifier)].pop_back();
 check(!CMarcoLiveStagedTP::Load(magic,identifier,restored));
}

void nonoverlapExitTests(){
 for(int d:{-1,1})for(int tf:{1,2,3,4,5}){
  auto p=plan(d);CTradeRejectionHistory h;event(h,d,200);source(h,d);
  eq(advance(h,p,100-d*2,260,0,tf).action,1);fill(p,100-d*2,260);
  string opp=d==1?"BR-BOS":"BL-BOS";
  h.Observe(opp,300,360,250,105,105);
  eq(advance(h,p,100-d*2,360,0,tf).action,0);eq(p.sequence.step,1);
  h.Observe(opp,400,460,260,105,105);
  eq(advance(h,p,100-d*2,460,0,tf).action,2);eq(p.sequence.step,2);
  // An overlapping first post-entry continuation must also wait for a new pivot.
  p=plan(d);h.Reset();preentry(h,d,"pre-entry-LB");
  h.Observe(opp,120,180,50,95,95);eq(advance(h,p,100-d*2,180,0,tf).action,0);
  h.Observe(opp,240,300,60,95,95);eq(advance(h,p,100-d*2,300,0,tf).action,2);
  // A direction interruption while waiting still cancels the outstanding second exit.
  p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260,0,tf);fill(p,100-d*2,260);
  h.Observe(opp,300,360,250,105,105);advance(h,p,100-d*2,360,0,tf);
  h.Observe(d==1?"BL-BOS":"BR-BOS",400,460,250,105,105);
  eq(advance(h,p,100-d*2,460,0,tf).action,0);eq(p.sequence.step,2);
 }
}

int main(){
 nonoverlapExitTests();
 preentryTests();
 multiTFTests<LiveObserver>();multiTFTests<BacktestObserver>();
 observerTests<LiveObserver>();observerTests<BacktestObserver>();
 for(int d:{-1,1}){
  for(bool firstProfit:{false,true})for(bool secondProfit:{false,true}){
   auto p=plan(d);CTradeRejectionHistory h;event(h,d,200);source(h,d);
   auto a=advance(h,p,100+d*(firstProfit?2:-2),259);eq(a.action,0);
   a=advance(h,p,100+d*(firstProfit?2:-2),260);eq(a.action,1);eq(a.share,firstProfit?.25:.5);
   eq(advance(h,p,100,260).action,0); // Pending requests cannot repeat.
   fill(p,100+d*(firstProfit?2:-2),260);eq(p.remaining,firstProfit?.75:.5);check(p.breakeven==firstProfit);
   eq(p.structureClosed[0],0);eq(p.sequence.closed[0],firstProfit?.25:.5);
   eq(advance(h,p,100,270).action,0); // Same event cannot become second.
   event(h,d,300,d==1?"BR-BOS":"BL-BOS");
   a=advance(h,p,100+d*(secondProfit?3:-3),360);
   double share=secondProfit?(firstProfit?.25:0):1;
   eq(a.share,share);eq(a.step,2);
   if(share>0)fill(p,100+d*(secondProfit?3:-3),360);
   eq(p.remaining,secondProfit?(firstProfit?.5625:.5):0);
   event(h,d,400,d==1?"BR-BOS":"BL-BOS");eq(advance(h,p,100,460).action,0);
  }
  auto p=plan(d);CTradeRejectionHistory h;event(h,d,200); // Unlinked structure never starts.
  eq(advance(h,p,100,260).action,0);source(h,d,300);
  eq(advance(h,p,100,300).action,0); // Later LB cannot retrofit the already observed event.
  p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260);fill(p,100-d*2,260);
  event(h,d,300,d==1?"BL-BOS":"BR-BOS");eq(advance(h,p,100,360).action,0);eq(p.sequence.step,2);
  // Cross-TF event cannot be the second event of an already selected sequence.
  p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260);fill(p,100-d*2,260);
  event(h,d,300,d==1?"BR-BOS":"BL-BOS");eq(advance(h,p,100,360,1,1).action,0);eq(p.sequence.step,1);
  // A reclassification invalidating the first event cancels the second close.
  h.Observe(d==1?"BSL-Swept":"SSL-Swept",200,360,150,105,105);
  eq(advance(h,p,100,360).action,0);eq(p.sequence.step,2);
  // Live close request, persistence, BE only on profitable partials, and no resend.
  for(bool profit:{false,true}){
   reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);
   advance(h,p,100+d*(profit?2:-2),260);save(p);CTrade trade;bid=ask=100+d*(profit?2:-2);
   check(CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1));
   eq(volume,profit?3:2);eq(sl,profit?100:100-d*10);
   auto st=load();eq(st.plan.sequence.step,1);check(!st.plan.sequence.pending);eq(st.plan.sequence.time[0],1000);
   eq(st.plan.sequence.closed[0],profit?.25:.5);eq(st.plan.structureClosed[0],0);
   CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(sends,1);
  }
  // Second live step uses the saved remainder and survives a reload between steps.
  for(bool firstProfit:{false,true})for(bool secondProfit:{false,true}){
   reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);
   advance(h,p,100+d*(firstProfit?2:-2),260);save(p);CTrade trade;
   bid=ask=100+d*(firstProfit?2:-2);CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
   auto st=load();event(h,d,300,d==1?"BR-BOS":"BL-BOS");
   advance(h,st.plan,100+d*(secondProfit?3:-3),360);check(CMarcoLiveStagedTP::Save(magic,identifier,st));
   bid=ask=100+d*(secondProfit?3:-3);clockNow+=60;
   CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
   eq(volume,secondProfit?(firstProfit?2.25:2):0);
   st=load();eq(st.plan.sequence.step,2);
   if(firstProfit && secondProfit)eq(st.plan.sequence.closed[1],.1875);
   if(!firstProfit && !secondProfit)eq(st.plan.sequence.closed[1],.5);
   if(!firstProfit && secondProfit){eq(st.plan.sequence.closed[1],0);eq(sends,1);eq(sl,100-d*10);}
  }
  // A rejected request retries the same intended amount, not another 25%.
  reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100+d*2,260);save(p);
  CTrade trade;bid=ask=100+d*2;mode=1;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(volume,4);eq(load().plan.sequence.requestedLots,1);
  mode=0;clockNow+=6;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(volume,3);eq(sends,2);
  // A timeout keeps the sequence pending until a real volume reduction is observed.
  reset(d);p=plan(d);h.Reset();event(h,d,200);source(h,d);advance(h,p,100-d*2,260);save(p);bid=ask=100-d*2;mode=2;
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(sends,1);eq(volume,4);
  CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);eq(sends,1);
  volume-=pending.volume;mode=0;CMarcoLiveStagedTP::Manage(trade,magic,identifier,"TEST",false,1,1);
  eq(load().plan.sequence.closed[0],.5);eq(volume,2);eq(sends,1);
  // Upgrade v3 once; later loads must not move the observation cursor forward.
  reset(d);save(plan(d));auto &old=files[CMarcoLiveStagedTP::Path(magic,identifier)];old.resize(332);
  int32_t v3=3;std::memcpy(old.data(),&v3,4);auto migrated=load();
  eq(migrated.plan.sequence.seen[0],1000);eq(files[CMarcoLiveStagedTP::Path(magic,identifier)].size(),676);
  clockNow=2000;eq(load().plan.sequence.seen[0],1000);
 }
 std::cout<<checks<<" opposing-sequence assertions passed\n";
}
