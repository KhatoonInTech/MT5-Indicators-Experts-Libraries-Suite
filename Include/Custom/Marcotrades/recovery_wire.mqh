#ifndef MARCO_RECOVERY_WIRE_MQH
#define MARCO_RECOVERY_WIRE_MQH
#include <Custom\Marcotrades\missed_entry_recovery.mqh>
#define MARCO_RECOVERY_EVENT 17342
struct SMarcoRecoveryRow {
 string symbol; int tf; SMarcoMissedEntry state;
 datetime coverage; double stop, finalTP;
};
class CMarcoRecoveryWire { public:
 static string Base(string token) { return "marcotrades\\Recovery\\"+token; }
 static bool Save(string token,int group,string symbol,datetime coverage,SMarcoRecoveryRow &rows[]) {
  string path=Base(token)+"_"+(string)group+".csv",temp=path+".pending";
  int f=FileOpen(temp,FILE_WRITE|FILE_CSV|FILE_ANSI,'|',CP_UTF8);if(f==INVALID_HANDLE)return false;
  FileWrite(f,"RECOVERY_SNAPSHOT_1",token,AccountInfoInteger(ACCOUNT_LOGIN),symbol,(long)coverage,ArraySize(rows));
  for(int i=0;i<ArraySize(rows);i++){
   SMarcoRecoveryRow r=rows[i];SMarcoMissedEntry s=r.state;
   FileWrite(f,r.tf,s.setupId,s.direction,s.entryMsc,s.observedMsc,DoubleToString(s.entryPrice,16),
    DoubleToString(s.lastBid,16),DoubleToString(s.lastAsk,16),s.profitMsc,s.lossMsc,s.neutralMsc,
    (int)s.completeHistory,(int)s.virtualClosed,DoubleToString(r.stop,16),DoubleToString(r.finalTP,16));
  }
  FileWrite(f,"END",token,ArraySize(rows));FileFlush(f);FileClose(f);
  return FileMove(temp,0,path,FILE_REWRITE);
 }
 static bool Load(string token,int group,string expected,SMarcoRecoveryRow &rows[],datetime &coverage) {
  string path=Base(token)+"_"+(string)group+".csv";
  int f=FileOpen(path,FILE_READ|FILE_CSV|FILE_ANSI,'|',CP_UTF8);if(f==INVALID_HANDLE)return false;
  if(FileSize(f)>4*1024*1024){FileClose(f);return false;}
  bool ok=FileReadString(f)=="RECOVERY_SNAPSHOT_1";
  ok=(FileReadString(f)==token)&&ok;ok=(StringToInteger(FileReadString(f))==AccountInfoInteger(ACCOUNT_LOGIN))&&ok;
  string symbol=FileReadString(f);ok=(symbol==expected)&&ok;
  coverage=(datetime)StringToInteger(FileReadString(f));int n=(int)StringToInteger(FileReadString(f));
  if(!ok || n<0 || n>4096 || coverage<=0 || coverage>TimeCurrent()){FileClose(f);return false;}
  ArrayResize(rows,n);
  for(int i=0;i<n;i++){
   ZeroMemory(rows[i]);rows[i].symbol=symbol;rows[i].coverage=coverage;
   rows[i].tf=(int)StringToInteger(FileReadString(f));rows[i].state.setupId=FileReadString(f);
   rows[i].state.direction=(int)StringToInteger(FileReadString(f));rows[i].state.entryMsc=StringToInteger(FileReadString(f));
   rows[i].state.observedMsc=StringToInteger(FileReadString(f));rows[i].state.entryPrice=StringToDouble(FileReadString(f));
   rows[i].state.lastBid=StringToDouble(FileReadString(f));rows[i].state.lastAsk=StringToDouble(FileReadString(f));
   rows[i].state.profitMsc=StringToInteger(FileReadString(f));rows[i].state.lossMsc=StringToInteger(FileReadString(f));
   rows[i].state.neutralMsc=StringToInteger(FileReadString(f));rows[i].state.completeHistory=(bool)StringToInteger(FileReadString(f));
   rows[i].state.virtualClosed=(bool)StringToInteger(FileReadString(f));rows[i].stop=StringToDouble(FileReadString(f));rows[i].finalTP=StringToDouble(FileReadString(f));
   SMarcoMissedEntry s=rows[i].state;
   if(rows[i].tf<=0 || s.setupId=="" || s.entryMsc<=0 || s.observedMsc<s.entryMsc ||
      s.entryPrice<=0 || !MathIsValidNumber(s.entryPrice) || (s.direction!=1 && s.direction!=-1) ||
      s.observedMsc>((long)TimeCurrent()+1)*1000 ||
      !MathIsValidNumber(rows[i].stop) || !MathIsValidNumber(rows[i].finalTP) || rows[i].stop<=0 || rows[i].finalTP<=0 ||
      (s.completeHistory && !CMarcoMissedEntryRecovery::QuoteValid(s.lastBid,s.lastAsk)) ||
      s.profitMsc<0 || s.lossMsc<0 || s.neutralMsc<0 ||
      (s.completeHistory && s.profitMsc+s.lossMsc+s.neutralMsc!=s.observedMsc-s.entryMsc))ok=false;
  }
  ok=(FileReadString(f)=="END")&&ok;ok=(FileReadString(f)==token)&&ok;ok=(StringToInteger(FileReadString(f))==n)&&ok;
  FileClose(f);return ok;
 }
};
#endif
