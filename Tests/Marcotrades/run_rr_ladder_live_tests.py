"""Run production ladder manager with a fake broker; never sends real orders."""
from pathlib import Path
import re, shutil, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
parts=[(root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text()]
parts.append('enum { PERIOD_M1=1 }; template<class...T> void Print(T...){}')
units=(root/'Include/Custom/Marcotrades/symbol_units.mqh').read_text(encoding='utf-8-sig')
parts.append('class CMarcoSymbolUnits { public: '+units[units.index('   static bool Buffer('):units.index('   static double PipSize(')]+' };')
for name in ('tp_vicinity.mqh','staged_tp.mqh','staged_tp_live.mqh'):
    s=(root/'Include/Custom/Marcotrades'/name).read_text(encoding='utf-8-sig')
    s=re.sub(r'^#include.*$','',s,flags=re.M)
    parts.append(re.sub(r'\blong\b','long long',s))
parts.append((root/'Tests/Marcotrades/rr_ladder_live_cases.cpp').read_text())
with tempfile.TemporaryDirectory(prefix='marco_ladder_live_') as folder:
    cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
    cpp.write_text('\n'.join(parts))
    subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
