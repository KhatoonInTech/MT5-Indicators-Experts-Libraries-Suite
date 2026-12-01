"""Production Gold IND mitigation and active blockade in both dropdown modes."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r\'\'\'",1)[0],str(adapter),'exec'),scope)
env=scope['env']
main=r'''
int main(){
 int checks=0;
 for(auto mode:{GOLD_IND_MITIGATION_WICK,GOLD_IND_MITIGATION_CLOSE})
 for(bool bull:{false,true})for(double close:{89.,90.,95.,100.,105.,110.,111.}){
 CGoldIndMitigation::Configure(mode);
 CInducementLogic zones;
 auto z=new CInducementZone();z->id="test";z->isBullish=bull;z->zoneLow=90;z->zoneHigh=110;
 z->createdTime=60;z->isInducement=true;z->qualifiedTime=120;zones.m_zones.Add(z);
 std::vector<datetime> times={180};std::vector<double> highs={112},lows={88},closes={close};
 zones.UpdateMitigations(0,times,highs,lows,closes);
 bool expected=mode==GOLD_IND_MITIGATION_WICK||(bull?close<90:close>110);
 if(z->isMitigated!=expected || z->mitigationTime!=(expected?180:0))return 1;
 ++checks;
 string blocked="",favoured="";
 CMarcoM1LBContext::ActiveIndDirections(bull,bull?120:80,240,1,zones,blocked,favoured);
 if((blocked!="")==expected)return 2;
 ++checks;
 // A subsequent real close confirms at that candle, never the earlier wick.
 if(!expected){times[0]=240;closes[0]=bull?89:111;zones.UpdateMitigations(0,times,highs,lows,closes);
 if(!z->isMitigated||z->mitigationTime!=240)return 3;++checks;}
 }
 std::cout<<checks<<" Gold IND mitigation / blockade checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_ind_mitigation_') as d:
 cpp,exe=Path(d)/'test.cpp',Path(d)/'test.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
