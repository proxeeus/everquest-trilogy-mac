#!/usr/bin/env python3
"""fn.py <module substring> <addr or name>... : print the decompiled C of functions containing the address / by name"""
import sys,re,glob,bisect
f=[x for x in glob.glob(__file__.rsplit('/scripts',1)[0]+'/out/*.c') if sys.argv[1] in x][0]
parts=re.split(r'^//@ ([0-9a-f]+)\n',open(f).read(),flags=re.M); A=[int(a,16) for a in parts[1::2]]; C=parts[2::2]
for q in sys.argv[2:]:
    if re.fullmatch(r'(0x)?[0-9a-f]{6,8}',q): i=bisect.bisect_right(A,int(q,16))-1; print('//@ %x'%A[i]); print(C[i])
    else:
        for a,c in zip(A,C):
            if re.search(r'\b'+q+r'\s*\(',c.split('{')[0]): print('//@ %x'%a); print(c)
