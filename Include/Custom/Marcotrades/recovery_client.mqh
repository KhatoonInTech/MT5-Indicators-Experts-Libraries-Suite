#ifndef MARCO_RECOVERY_CLIENT_MQH
#define MARCO_RECOVERY_CLIENT_MQH
#include <Custom\Marcotrades\recovery_config.mqh>
#include <Custom\Marcotrades\recovery_wire.mqh>
#include <Custom\Marcotrades\symbol_units.mqh>

// The live side never replays bars or requests tick history. A notification
// reads one bounded snapshot and can resume the existing scan on a current
// return quote. Timer maintenance also polls, in case a notification is lost.
class CMarcoRecoveryClient {
  int EntrySeconds(int setupTF) {
   return PeriodSeconds((ENUM_TIMEFRAMES)(m_config.InpEntryTF>0 ? m_config.InpEntryTF : setupTF));
  }
 private:
  SMarcoRecoveryConfig m_config;
  SMarcoRecoveryRow m_rows[];
  string m_symbols[],m_waiting[];
  datetime m_coverage[],m_started,m_heartbeat;
  bool m_dirty[],m_active;
  int m_cursor;
  long m_stamp;
  string Key(string symbol,int tf,string id) { return symbol+"|"+(string)tf+"|"+id; }
  string DecisionKey(string symbol,int tf,string id) {
   string value=m_config.server+"|"+(string)m_config.account+"|"+(string)m_config.InpMagicNumber+"|"+Key(symbol,tf,id);
   ulong hash=14695981039346656037;
   for(int i=0;i<StringLen(value);i++){hash^=(ulong)StringGetCharacter(value,i);hash*=1099511628211;}
   return "MRR.done."+(string)hash;
  }
  int Group(string symbol) { for(int i=0;i<ArraySize(m_symbols);i++)if(m_symbols[i]==symbol)return i;return -1; }
  int Find(string symbol,int tf,string id) {
   for(int i=0;i<ArraySize(m_rows);i++)if(m_rows[i].symbol==symbol && m_rows[i].tf==tf && m_rows[i].state.setupId==id)return i;
   return -1;
  }
  bool Waiting(string symbol,int tf,string id) {
   string key=Key(symbol,tf,id);for(int i=0;i<ArraySize(m_waiting);i++)if(m_waiting[i]==key)return true;return false;
  }
  void Persist(int i) {
   if(i<0)return;
   if(GlobalVariableSet(DecisionKey(m_rows[i].symbol,m_rows[i].tf,m_rows[i].state.setupId),(double)TimeCurrent())==0)
      Print("[RECOVERY STATE ERROR] Decision could not be persisted; current instance remains blocked.");
  }
 public:
  CMarcoRecoveryClient(){m_active=false;m_cursor=0;m_heartbeat=0;m_started=0;m_stamp=0;}
  bool Start(SMarcoRecoveryConfig &config) {
   Stop();m_config=config;m_started=config.started;m_heartbeat=TimeLocal();m_cursor=0;
   string generation="MRR.seq."+(string)ChartID();
   m_stamp=(long)TimeLocal();
   if(GlobalVariableCheck(generation))m_stamp=(long)MathMax((double)m_stamp,GlobalVariableGet(generation)+1);
   if(GlobalVariableSet(generation,(double)m_stamp)==0)return false;
   m_config.token=(string)ChartID()+"_"+(string)m_stamp;
   m_config.parent=ChartID();m_config.account=AccountInfoInteger(ACCOUNT_LOGIN);
   m_config.server=AccountInfoString(ACCOUNT_SERVER);
   int count=StringSplit(config.symbols,',',m_symbols);
   if(count<1 || ArraySize(config.timeframes)<1)return false;
   ArrayResize(m_coverage,count);ArrayInitialize(m_coverage,0);
   ArrayResize(m_dirty,count);ArrayInitialize(m_dirty,true);
   ArrayResize(m_rows,0);ArrayResize(m_waiting,0);
   if(!CMarcoRecoveryConfig::Save(CMarcoRecoveryWire::Base(m_config.token)+".job",m_config))return false;
   GlobalVariableSet("MRR.hb."+(string)ChartID(),(double)m_heartbeat);
   if(GlobalVariableSet("MRR.job."+(string)ChartID(),(double)m_stamp)==0)return false;
   m_active=true;
   PrintFormat("[RECOVERY] Live chart=%I64d; attach marco_recovery_worker once on a separate chart. Historical candidates wait for matching, current history.",ChartID());
   return true;
  }
  void Stop() {
   if(m_active)GlobalVariableDel("MRR.job."+(string)ChartID());
   m_active=false;
  }
  bool Event(int id,long group,string token) {
   if(!m_active || id!=CHARTEVENT_CUSTOM+MARCO_RECOVERY_EVENT || token!=m_config.token || group<0 || group>=ArraySize(m_dirty))return false;
   m_dirty[(int)group]=true;Refresh((int)group);
   MqlTick quote;if(!SymbolInfoTick(m_symbols[(int)group],quote))return false;
   double proximity=m_config.InpProximityPips*CMarcoSymbolUnits::PipSize(m_symbols[(int)group]);
   for(int i=0;i<ArraySize(m_rows);i++){
    SMarcoMissedEntry state=m_rows[i].state;
    if(m_rows[i].symbol!=m_symbols[(int)group] || !state.completeHistory || state.retired || state.entered || state.virtualClosed ||
       quote.time/EntrySeconds(m_rows[i].tf)<=state.entryMsc/(1000*EntrySeconds(m_rows[i].tf)) || state.observedMsc!=quote.time_msc || state.lastBid!=quote.bid || state.lastAsk!=quote.ask)continue;
    double price=state.direction==1?quote.ask:quote.bid;
    if(MathAbs(price-state.entryPrice)<=MathMax(0.0,proximity)+1e-10)return true;
   }
   return false;
  }
  void Pulse() {
   if(!m_active)return;
   // A new broker day has a new replay session; old snapshots cannot cross it.
   if(TimeCurrent()/86400!=m_config.started/86400){
    SMarcoRecoveryConfig next=m_config;next.started=TimeCurrent();next.capital=AccountInfoDouble(ACCOUNT_BALANCE);
    Start(next);return;
   }
   datetime wall=TimeLocal();
   // Keep the startup boundary fixed. A slow heartbeat is not evidence that
   // this setup missed an executable entry; the entry path records expiry.
   if(wall!=m_heartbeat){GlobalVariableSet("MRR.hb."+(string)ChartID(),(double)wall);m_heartbeat=wall;}
   int g=m_cursor++;if(m_cursor>=ArraySize(m_symbols))m_cursor=0;
   // Poll as well as consuming notifications: a dropped event cannot lose an update.
   if(!m_dirty[g] && (GetTickCount64()%10)!=0)return;
   Refresh(g);
  }
  void Refresh(int g) {
   if(!m_active || g<0 || g>=ArraySize(m_symbols))return;
   SMarcoRecoveryRow incoming[];datetime coverage=0;
   if(!CMarcoRecoveryWire::Load(m_config.token,g,m_symbols[g],incoming,coverage) || coverage<m_coverage[g])return;
   for(int old=0;old<ArraySize(m_rows);old++)if(m_rows[old].symbol==m_symbols[g]){
    bool retained=false;for(int j=0;j<ArraySize(incoming);j++)
       if(m_rows[old].tf==incoming[j].tf && m_rows[old].state.setupId==incoming[j].state.setupId)retained=true;
    if(!retained)return; // A restarted helper cannot erase an already published original entry.
   }
   for(int i=0;i<ArraySize(incoming);i++){
    bool knownTF=false;for(int j=0;j<ArraySize(m_config.timeframes);j++)if(m_config.timeframes[j]==incoming[i].tf)knownTF=true;
    if(!knownTF)return;
    for(int j=0;j<i;j++)if(incoming[j].tf==incoming[i].tf && incoming[j].state.setupId==incoming[i].state.setupId)return;
    int old=Find(incoming[i].symbol,incoming[i].tf,incoming[i].state.setupId);
    if(old>=0 && (incoming[i].state.entryMsc!=m_rows[old].state.entryMsc ||
       incoming[i].state.direction!=m_rows[old].state.direction || incoming[i].state.entryPrice!=m_rows[old].state.entryPrice ||
       incoming[i].state.observedMsc<m_rows[old].state.observedMsc))return;
   }
   // Validate the complete batch before changing the in-memory view.
   for(int i=0;i<ArraySize(incoming);i++){
    int old=Find(incoming[i].symbol,incoming[i].tf,incoming[i].state.setupId);
    if(old<0){old=ArraySize(m_rows);ArrayResize(m_rows,old+1);ZeroMemory(m_rows[old]);}
    bool retired=m_rows[old].state.retired || GlobalVariableCheck(DecisionKey(incoming[i].symbol,incoming[i].tf,incoming[i].state.setupId));
    bool entered=m_rows[old].state.entered,closed=m_rows[old].state.virtualClosed;
    m_rows[old]=incoming[i];m_rows[old].state.retired=retired;m_rows[old].state.entered=entered;
    m_rows[old].state.virtualClosed=m_rows[old].state.virtualClosed || closed;
   }
   m_coverage[g]=coverage;m_dirty[g]=false;
  }
  // -2: retired/completed, -1: reconstruction pending, 0: fresh, 1: missed.
  int Mode(string symbol,int tf,string id,datetime eligible,datetime now,datetime touch=0) {
   if(!m_active || m_config.account!=AccountInfoInteger(ACCOUNT_LOGIN) || m_config.server!=AccountInfoString(ACCOUNT_SERVER))return -1;
   int n=Find(symbol,tf,id),g=Group(symbol);
   if(n>=0 && (m_rows[n].state.retired || m_rows[n].state.entered || m_rows[n].state.virtualClosed))return -2;
   if(n>=0 && now/EntrySeconds(tf)>m_rows[n].state.entryMsc/(1000*EntrySeconds(tf)))return 1;
   if(Waiting(symbol,tf,id))return n>=0?1:-1;
   // Touch age is not entry age: CHoCH / momentum confirmation can take minutes.
   // Only pre-start history, an explicitly missed window, or a published original
   // entry needs reconstruction. Fresh live setups never wait on helper coverage.
   if(eligible<=m_started && (g<0 || m_coverage[g]<now-now%60))return -1;
   return 0;
  }
  void Missed(string symbol,int tf,string id) {
   if(Waiting(symbol,tf,id))return;
   int n=ArraySize(m_waiting);ArrayResize(m_waiting,n+1);m_waiting[n]=Key(symbol,tf,id);
  }
  bool Ready(string symbol,int tf,string id,int direction,const MqlTick &quote,double proximity) {
   int n=Find(symbol,tf,id),g=Group(symbol);
   if(!m_active || n<0 || g<0 || m_rows[n].state.direction!=direction)return false;
   if(m_rows[n].state.retired || m_rows[n].state.entered)return false;
   if(m_rows[n].state.virtualClosed)return false;
   if(m_coverage[g]<quote.time-quote.time%60 || m_rows[n].state.lastBid!=quote.bid || m_rows[n].state.lastAsk!=quote.ask)return false;
   double price=direction==1?quote.ask:quote.bid;
   // Existing proximity is only the return-price envelope. All live touch,
   // pivot, opposing-LB/structure and prevention checks must precede this call.
   bool returned=MathAbs(price-m_rows[n].state.entryPrice)<=MathMax(0.0,proximity)+1e-10;
   return returned && m_rows[n].state.completeHistory && m_rows[n].state.observedMsc==quote.time_msc;
  }
  bool Permit(string symbol,int tf,string id,int direction,const MqlTick &quote,double proximity) {
   if(!Ready(symbol,tf,id,direction,quote,proximity))return false;
   int n=Find(symbol,tf,id);
   // Commit a majority decision only after the live caller's broker preflight.
   bool returned=true;
   ENUM_MARCO_RECOVERY_DECISION decision=CMarcoMissedEntryRecovery::Evaluate(m_rows[n].state,quote.time_msc,returned,true,true);
   if(decision==RECOVERY_SKIP){Persist(n);PrintFormat("[RECOVERY SKIP] %s TF=%d LB=%s original=%s profit_ms=%I64d loss_ms=%I64d neutral_ms=%I64d",symbol,tf,id,
       TimeToString((datetime)(m_rows[n].state.entryMsc/1000),TIME_DATE|TIME_SECONDS),m_rows[n].state.profitMsc,m_rows[n].state.lossMsc,m_rows[n].state.neutralMsc);}
   return decision==RECOVERY_ALLOW;
  }
  void Entered(string symbol,int tf,string id) {
   int n=Find(symbol,tf,id);if(n>=0){m_rows[n].state.entered=true;Persist(n);}
  }
};
CMarcoRecoveryClient g_marcoRecovery;
#endif
